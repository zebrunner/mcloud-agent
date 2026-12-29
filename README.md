# Zebrunner Device Farm (Android and iOS agent)

The agent runs the containers of every device of a Linux or macOS server: the connector (the only point of contact with
the device), STF, Appium and the artifacts uploader (with S3, see [Recordings](#recordings)). The connector takes the device whatever its connection is, the STF and
Appium containers always take adb, usbmuxd and WebDriverAgent from it.

| Device | Connection | Linux | macOS |
| --- | --- | --- | --- |
| Android phone, tablet, TV | `usb` | adb server of the connector (USB passed in) | adb server of the host (a launch agent), the connector forwards the device to its own adb server |
| Android | `wireless` | adb connect of the connector | adb connect of the connector |
| Android emulator (AVD, Genymotion, a container Android) started outside the farm | `android-sim` | adb connect of the connector to the `address` of the emulator | the same, an AVD of the Mac is `host.docker.internal:5555` |
| iPhone, iPad, Apple TV HD | `usb` | usbmuxd of the connector | usbmuxd of the host, the connector installs and starts WebDriverAgent over it |
| iPhone, iPad, Apple TV over Wi-Fi | `wireless` | netmuxd of the connector at `address` (paired over USB first) | usbmuxd of the host (paired with the Mac) |
| iOS, iPadOS, tvOS simulator | `ios-sim` | - | the connector runs `xcrun simctl` of the host over ssh |
| any iOS device whose WebDriverAgent is started by another tool (e.g. Apple TV 4K with tvOS 17+) | `proxy` | the connector relays WebDriverAgent of `address` | the same |

iOS 17.0 - 17.4.0 has a tunnel over the USB of a Linux host only (go-ncm); with the other connections WebDriverAgent of such a
device must be started outside the containers.

Feel free to support the development with a [**donation**](https://www.paypal.com/donate/?hosted_button_id=MNHYYCYHAKUVA) for the next improvements.

<p style="text-align: center">
  <a href="https://zebrunner.com/"><img alt="Zebrunner" src="https://github.com/zebrunner/zebrunner/raw/master/docs/img/zebrunner_intro.png"></a>
</p>

## Hardware requirements

| | Requirements |
| --- | --- |
| <b>Operating System</b> | Ubuntu 22.04+ (on 25.10+ see [sudo-rs](#troubleshooting))<br> macOS 13 (Ventura)+, Apple Silicon or Intel |
| <b>       CPU      </b> | 8+ Cores |
| <b>      Memory    </b> | 32 Gb RAM |
| <b>    Free space  </b> | SSD 128Gb+ of free space |

## Software prerequisites

- Install docker: [Docker Engine](https://docs.docker.com/engine/install/) on Linux, [Docker Desktop](https://docs.docker.com/desktop/setup/install/mac-install/) on macOS.
- Linux: the user of the agent runs docker without sudo (the deploy pulls the images, `zebrunner.sh` and `zebrunner-farm` manage the containers as this user): `sudo usermod -aG docker $USER`, then log in again.
- Install [ansible](https://docs.ansible.com/ansible/latest/installation_guide/intro_installation.html) 2.10+ (the playbooks use `ansible.builtin` module names, tested with ansible-core 2.22, the version of CI in `tests/requirements-lint.txt`), e.g. `pip install ansible-core`.
- python3 and curl: `./zebrunner.sh join` and `doctor` need them. They read and write the settings with PyYAML of `python3` or, without it there, of the python of ansible (`ansible-playbook --version` shows it); `ZEBRUNNER_PYTHON` sets another one.
- macOS on Apple Silicon: install Rosetta 2 and let Docker Desktop use it: the image of appium is `linux/amd64` only and runs much slower under the QEMU emulation of Docker Desktop without it:

  ```bash
  softwareupdate --install-rosetta --agree-to-license
  ```

  then turn on *Use Rosetta for x86_64/amd64 emulation on Apple Silicon* in Docker Desktop (Settings, General) and restart it. `./zebrunner.sh setup` and `./zebrunner.sh status` report it.
- macOS: install socat utility to share usbmuxd websocket into the device containers
  > valid path to socat binary should be `/usr/local/bin/socat`
  > on Apple Silicon Homebrew installs it to `/opt/homebrew/bin/socat`, link it: `sudo ln -s /opt/homebrew/bin/socat /usr/local/bin/socat`
- The server of [mcloud](https://github.com/zebrunner/mcloud) is set up and started: the devices connect to it.

## Clone and setup

- The folder of the agent holds the settings and the secrets of the host (`config/`) and its backups (`backup/`): a folder of its own, not the home folder of a person. A recommendation for a new host, not a requirement (a deployed folder stays where it is: the deploy writes its path into the settings of `zebrunner-farm`, and `config/settings.yml` may have paths in it):

  | OS | Folder | Why |
  | --- | --- | --- |
  | Linux | `/opt/zebrunner/mcloud-agent`, of the user of the agent, the parent `750` | `/opt` is the place of the add-on software of a host (the Filesystem Hierarchy Standard): the deployment does not depend on the account of a person; the deploy puts the files of the system in their places itself (`/usr/local`, `/etc/udev/rules.d`, `/etc/systemd/system`, `/etc/wireguard`) |
  | macOS | `~/zebrunner/mcloud-agent` of the user of the agent | the launch agents are of the user (`~/Library/LaunchAgents`); Docker Desktop shares `/Users`, `/Volumes`, `/private` and `/tmp` with its containers by default, not `/opt`: the containers of the devices mount the files of the settings |

  The files the settings point to go next to it: the WebDriverAgent of `WDA_FILE`, the supervision identity of `MDM_SUPERVISION_P12` (e.g. `/opt/zebrunner/WebDriverAgent.ipa`, `config/supervision.p12`; on macOS in `~/zebrunner`); the Developer Disk Images are in the folder by default (`DDI_DIR` empty: `DeveloperDiskImages`).

  ```bash
  sudo install -d -o "$USER" -g "$(id -gn)" -m 750 /opt/zebrunner
  git clone https://github.com/zebrunner/mcloud-agent.git /opt/zebrunner/mcloud-agent
  ```

- Clone mcloud-agent repository and execute setup procedure

  ```bash
  git clone https://github.com/zebrunner/mcloud-agent.git
  cd mcloud-agent
  ./zebrunner.sh setup
  ```

- The setup asks whether the containers of the devices start after a boot: `Start the containers of the devices after a boot (autostart)? [Y/n]`, yes by default (Enter keeps an earlier `AUTOSTART: false`; without a terminal, e.g. `./zebrunner.sh setup < /dev/null`, the default is taken), its answer is `AUTOSTART` of `config/settings.yml` and the deploy installs the autostart by it, see [Autostart](#autostart).
- The setup ends with the numbered next steps: the invite of this host on the MCloud server, `./zebrunner.sh join`, the devices, `./zebrunner.sh doctor`, `./zebrunner.sh ansible` and `zebrunner-farm start`. With the [WireGuard tunnel](#wireguard-tunnel) `./zebrunner.sh ansible` sets the tunnel up: the doctor before it checks the settings and the enrollment and warns that the tunnel is not deployed yet, the doctor after it checks the tunnel and the network to MCloud through it.

## Settings

The local settings of the host are in `config/`, out of git; `./zebrunner.sh setup` makes them from the examples (an existing file is kept, its copy goes to `<file>.bak`):

| File | What it is | Example |
| --- | --- | --- |
| `config/settings.yml` | the settings of the host, the same for Linux and macOS: the connection to MCloud of `./zebrunner.sh join`, S3, WebDriverAgent, the [autostart](#autostart) (`AUTOSTART`), the [variables of the containers](#container-variables) (`APPIUM_ENV`, ...: the example documents every one); mode 600, it has secrets | `config/settings.yml.original` |
| `config/devices.yml` | the list of the devices (`devices:`), with the [variables of the containers](#container-variables) of a device (`env`) | `config/devices.yml.original` (Linux), `config/mac-devices.yml.original` (macOS) |

The other files of the settings are in git, do not change them: `git pull` brings their new values. A line of `config/settings.yml` overrides any of them:

| File | What it is |
| --- | --- |
| `versions.yml` | the images of the devices and their versions; `ALPINE_IMAGE`, `ALPINE_VERSION`: the image of the [encrypted backup](#encrypted-backup) |
| `roles/common/defaults/main.yml` | the values by default of both OS: the options of Appium (`APPIUM_RELAXED_SECURITY`, ...), `RESTARTS_LIMIT`, the [memory limits](#memory-limits) of the containers of a device (`*_MEMORY_LIMIT`), `DEVICE_UNAVAILABLE_TIMEOUT` and `DEVICES_WATCHDOG_INTERVAL` (see [Wireless devices](#wireless-devices) and [Devices watchdog](#devices-watchdog)), `PAIR_WATCHDOG_INTERVAL: 300` and `PAIR_REPAIR_INTERVAL: 3600` (see [Pair watchdog](#pair-watchdog)), `DEVICE_PORTS` empty (the ports of the devices are in `config/devices.yml`, see [Port pool](#port-pool)), `STF_DOCKER_NETWORK` (`infra`: the docker network of the containers of the devices, the deploy and `zebrunner-farm` create it), `CONNECTOR_PEER_FILTER` (`true`, see [Docker network](#docker-network)), the empty optional settings (`STF_API_URL`, `S3_*`, `WDA_FILE`, `WDA_BUNDLEID`, the supervision identity of the [MDM](#mdm) `MDM_SUPERVISION_P12*`), the [WireGuard tunnel](#wireguard-tunnel) off (`WG_ENABLED: false`, the empty `WG_*`, `WG_PERSISTENT_KEEPALIVE: 25`, `MCLOUD_ALLOW_PLAINTEXT_NODE: false`), the [grid registration](#grid-registration) over TLS (`GRID_TLS: true`): a line of them removed from `config/settings.yml` is the value by default, the [Developer Disk Images](#developer-disk-images) (`DDI_*`), the [WebDriverAgent log](#webdriveragent-log) off (`SHARE_WDA_LOG: false`), `AUTOSTART` empty (the deploy keeps the [autostart](#autostart) as it is), the [encrypted backup](#encrypted-backup) off (`BACKUP_AGE_RECIPIENTS` empty, `BACKUP_KEEP: 7`), the [metrics](#metrics) off (`METRICS_ENABLED: false`, `METRICS_ADDRESS: 0.0.0.0`, `METRICS_PORT: 9466`, `METRICS_TOKEN` empty), the defaults of the agent of the [variables of the containers](#container-variables) (`APPIUM_ENV_DEFAULTS`: the card and the time stamps of the videos, `*_ENV_DEFAULTS`) and their maps empty (`APPIUM_ENV`, ...) |
| `roles/devices/defaults/main.yml`, `roles/mac-devices/defaults/main.yml` | the values by default of the OS: `STF_PROVIDER_NAME`; `USB_DEVICE_GROUP` of Linux (`plugdev`: the group of the device nodes of the USB devices, see [Linux OS](#linux-os)); `USBMUXD_SOCKET_ADDRESS`, `ADB_SERVER_SOCKET_ADDRESS`, `SIMULATOR_USER` (`mcloud-sim`) and `SIMULATOR_SSH_FROM` (`127.0.0.1,::1`) of macOS, see [iOS simulators](#ios-simulators) |

The playbooks load them in this order: the values by default of the roles, `versions.yml`, `config/settings.yml`, `config/devices.yml`. The deploy renders the settings zebrunner-farm runs with into `/usr/local/etc/zebrunner-farm.env`: udev and launchd run it without the environment of the user, a change of `config/` needs `./zebrunner.sh ansible` (`./zebrunner.sh doctor` reports the settings that differ). `./zebrunner.sh backup` keeps the two files of `config/` in a private folder `backup/bak_<time>_<random>/config/`, `restore` puts them back; the code of the agent is not in a backup, it comes from git (`git pull`). With `BACKUP_AGE_RECIPIENTS` the backup also writes an encrypted archive of the secrets of the host, see [Encrypted backup](#encrypted-backup).

The earlier versions kept everything in `roles/devices/vars/main.yml` (Linux) or `roles/mac-devices/vars/main.yml` (macOS), and the images and the options of Appium in `defaults/main.yml` (now `versions.yml` and `roles/common/defaults/main.yml`). Such a `vars/main.yml` overrides `config/`, so the deploy and `./zebrunner.sh doctor` refuse it. `./zebrunner.sh migrate` moves them: it shows the changes of `config/` (the secrets hidden) and asks first, then writes the settings that differ from the ones the deploy has already into `config/settings.yml` and the `devices:` into `config/devices.yml` (the previous files are kept as `*.bak`), and renames the files of the earlier version to `*.migrated`. With a local change of `defaults/main.yml`, `git pull` stops: keep a copy, drop the change, pull, then migrate the copy:

```bash
cp defaults/main.yml defaults.local.yml && git checkout defaults/main.yml && git pull
./zebrunner.sh migrate defaults.local.yml
```

## Node enrollment

Every device host joins [MCloud](https://github.com/zebrunner/mcloud#nodes) with its own token: the administrator of MCloud invites it, the host enrolls itself, no secret is copied by hand.

1. On the MCloud server: `./zebrunner.sh node-invite <label> <address>`. The label is the name of the host (`a-z`, `0-9`, `-`), the address is the one the MCloud server connects to: the hub registers the Appium nodes by it, stf-proxy takes the screens from it (in the network of the MCloud server the address there, see [Device hosts in a private network](#device-hosts-in-a-private-network); on the MCloud server itself its LAN address, see [Devices on the MCloud server](#devices-on-the-mcloud-server)). With the [WireGuard tunnel](#wireguard-tunnel) of MCloud on, the invite has no address (`./zebrunner.sh node-invite <label>`): MCloud gives the host an address of the tunnel. It prints a join string, valid once and for a limited time; a new invite of the label replaces it.
2. On this host: `./zebrunner.sh join` asks for the join string (hidden; or on stdin: never in the command line, where it stays in the shell history) and enrolls the host:
   - it makes the CURVE key of the host if there is none and sends its public key, never the secret one;
   - it makes a new WireGuard key pair of the host and sends its public key (`wgPublicKey`, MCloud without the [WireGuard tunnel](#wireguard-tunnel) ignores it); the private key is written to the settings only when MCloud has the tunnel on;
   - it talks to MCloud over HTTPS and trusts only the server whose TLS key is the pinned one of the join string (a self-signed certificate is fine, another key stops the enrollment);
   - it writes the connection to MCloud into `config/settings.yml` (mode 600, the previous settings are kept in `settings.yml.bak-join-<time>`).
3. `./zebrunner.sh doctor`, `./zebrunner.sh ansible` and `zebrunner-farm start` (`restart` for the existing containers). With the [WireGuard tunnel](#wireguard-tunnel) the deploy sets the tunnel up: run `./zebrunner.sh doctor` again after it, the checks through the tunnel wait for the deploy.

The settings of the connection, written by `join` (do not change them by hand, a new join string replaces them):

| Setting | Value |
| --- | --- |
| `MCLOUD_URL`, `MCLOUD_TLS_PIN` | the API of MCloud on the address of the join string and the pin of its TLS key: `./zebrunner.sh doctor` checks the enrollment with them (for a certificate of a public CA with the CAs of the system instead of the pin, see [TLS of MCloud](#tls-of-mcloud)) |
| `MCLOUD_NODE_TOKEN` | the token of this host: appium registers in mcloud-grid with it (`NODE_REGISTRATION_TOKEN` of appium), STF of the devices authenticates to the storage and proves its devices with it (`STF_NODE_TOKEN` of mcloud-device) |
| `STF_PROVIDER_HOST` | the address of the invite |
| `PUBLIC_IP`, `PUBLIC_IP_PORT`, `PUBLIC_IP_PROTOCOL` | the public URL of MCloud: the devices upload the screenshots and download the apps there |
| `STF_PROVIDER_CONNECT_*`, `SELENIUM_HUB_HOST`, `SELENIUM_HUB_PORT` | the triproxies of STF and mcloud-grid on the address of the join string |
| `STF_ZMQ_CURVE_SERVER_PUBLIC_KEY`, `STF_ZMQ_CURVE_SECRET_KEY` | the CURVE keys of ZeroMQ: the one of the server and the one of this host, see [ZeroMQ security](#zeromq-security) |
| `WG_ENABLED`, `WG_PRIVATE_KEY`, `WG_ADDRESS`, `WG_SERVER_ADDRESS`, `WG_SERVER_PUBLIC_KEY`, `WG_ENDPOINT`, `WG_NETWORK`, `WG_PERSISTENT_KEEPALIVE` | the [WireGuard tunnel](#wireguard-tunnel) to MCloud when MCloud has it on, otherwise not written (a join of MCloud without the tunnel turns off the tunnel of an earlier join: `WG_ENABLED: false`, the others empty) |

`REMOTE_CONNECT_HOST` is set by hand when needed, see [Device hosts in a private network](#device-hosts-in-a-private-network).

Security:

- the token is of this host only: MCloud keeps its hash, binds it to the address of the host and to its devices, and revokes it alone (`./zebrunner.sh nodes revoke <label>` of mcloud);
- `config/settings.yml` and the deployed settings of `zebrunner-farm` (`/usr/local/etc/zebrunner-farm.env`) have the secrets of the host: `config/settings.yml` is mode 600, the settings of `zebrunner-farm` are readable by root and the user of the deploy only (Linux: mode 640, the group of the user; macOS: mode 600, the user); the script `zebrunner-farm` has no secret and passes them to docker in its environment (`-e NAME` without the value), not in its arguments that every local user sees (`ps`); the users of the `docker` group can read the variables of the containers anyway, they are root on the host;
- a new join string (`node-invite` of the same label) replaces the token and the key of the host: run `./zebrunner.sh join` again to rotate them;
- `./zebrunner.sh doctor` asks MCloud about this host (enrolled, active, its address, the devices STF knows and binds to it) and reports the settings readable by other users.

## Run ansible playbook

- `./zebrunner.sh ansible` runs `agent.yml` on both OS: its first play groups the hosts by their OS (`os_Linux`, `os_Darwin` of `hosts`), the next ones deploy the role of each OS.
- The images of the devices are pinned in `versions.yml`: `DEVICE_VERSION` (mcloud-device), `APPIUM_VERSION`, `IOS_CONNECTOR_VERSION`, `ANDROID_CONNECTOR_VERSION` and `UPLOADER_VERSION`. mcloud-device must be the one of the STF of [mcloud](https://github.com/zebrunner/mcloud) (`TAG_STF` of its `.env`). Another version is a line of `config/settings.yml` (see [Settings](#settings)). On `develop` they are `develop-latest`, the newest image of the `develop` of each repository (`UPLOADER_VERSION` is a release, artifacts-uploader has no such image); the deploy pulls them again. A release pins them to the latest releases of their repositories (`make release`, see [Development](#development)).
- [Optional] To compare images in the tests (the Appium images plugin) appium needs the image of its `appium-image` stage, the `-img` postfix of its version. It is not published: build it with [appium](https://github.com/zebrunner/appium#build) (`make build VERSION=<version>-img TARGET=appium-image`) on every device host (the deploy keeps a local image it cannot pull) or push it to a registry of yours, and set it in `config/settings.yml`:

  ```yaml
  APPIUM_IMAGE: registry.example.com/zebrunner/appium
  APPIUM_VERSION: <version>-img
  ```

  > The published appium images: <https://gallery.ecr.aws/zebrunner/appium>

### Linux OS

- update `config/settings.yml` and `config/devices.yml` files according to the obligatory/optional comments inside (see [Settings](#settings)).
  > Register all whitelisted Android and iOS devices with their udids!
  > The deploy validates the devices: obligatory settings, the characters of the ids, names and locations (letters, digits, `_`, `.`, `-`), unique ids and names, the size of `min_port`-`max_port` (4 ports of an Android device besides `connect_port`), and host ports (`appium_port`, `min_port`-`max_port`, `connect_port`) not shared by devices. `adb_port` is not used on Linux; `connect_port` (optional, Android) is the remote debug port of STF. With [`DEVICE_PORTS`](#port-pool) the ports left out are taken from that range.
- Run ansible-playbook script to download the required components (the connector of the platforms of the registered devices only) and set up udev rules:

  ```bash
  ./zebrunner.sh ansible
  ```

  > To deploy again without the download of the images, e.g. after a change of `config/devices.yml`, use the command below. It runs the whole role of the OS (the checks, `zebrunner-farm` and its settings, the list of the devices, the udev rules and the systemd units) and keeps the running containers of the devices: `zebrunner-farm restart <devices>` creates them with the new settings.

  ```bash
  ./zebrunner.sh ansible devices
  ```

  > The arguments after `ansible` or `ansible devices` are passed to ansible-playbook, e.g. `-vvv`; a run that changes nothing (`--check`, `--syntax-check`, `--list-tasks`) does not offer to remove the running containers. The agent is deployed for the user who runs `./zebrunner.sh` (the inventory `hosts` connects locally, the files and the launch agents are of its `USER` and `HOME`), so `--user` has no effect: run it as that user. The sudo password is asked interactively: do not pass it in the command line, where it stays in the shell history and is visible in the processes list.

  ```bash
  ./zebrunner.sh ansible devices -vvv
  ```

- Running containers of the devices keep the settings and the images they were created with: `./zebrunner.sh ansible` lists them and offers to remove them first (`zebrunner-farm down`, Enter is yes), otherwise run `zebrunner-farm restart` after the deploy.
- Run `zebrunner-farm start` to create the containers of the devices connected before the deploy and of the wireless, emulator and proxy devices: udev starts the containers of a USB device on its next connection only.
- Devices management script is deployed to /usr/local/bin/zebrunner-farm (the same script on Linux and macOS), its settings to /usr/local/etc/zebrunner-farm.env (see [Settings](#settings)). The scripts it sources and runs (`patch/utility.sh`, `patch/ui.sh`, and `patch/usb_stats.py`, `patch/usb_map.py` of `doctor usb-stats` and `usb-map`, `patch/metrics.py` of the [metrics](#metrics)) are copied to /usr/local/lib/zebrunner-farm, owned by root (`ZEBRUNNER_FARM_LIB` of its settings): the units of udev run `zebrunner-farm` as root (and `doctor usb-stats` may run with sudo), so it never runs a file of the clone of the agent, which its user can change. A change of these scripts in git needs `./zebrunner.sh ansible` (`./zebrunner.sh doctor` reports the copies that differ).
- Udev rules with whitelisted devices are in /etc/udev/rules.d/90_mcloud.rules: a connection of a USB device starts the systemd unit `mcloud-device-restart@<id>`, a disconnection `mcloud-device-down@<id>` (`/etc/systemd/system`), which run `zebrunner-farm restart` or `down` for it. udev only queues the job: its programs are killed after the event (180 s), the containers may need longer (the images are pulled). A disconnection cancels an unfinished restart and the other way round.
- The device nodes of the USB devices of the rules are of root and the group `USB_DEVICE_GROUP` (`plugdev` by default, the deploy creates it when it is missing) with mode 660: docker passes the device into its connector, which runs as root; the other local users get no raw USB access to the devices (the earlier rules had mode 666). The deploy applies the mode to the devices plugged in already (`udevadm trigger --action=change`, no unit of a device starts); a person who runs `adb` of the host against a device needs the group.
- The commands of one device (`zebrunner-farm start`, `stop`, `restart`, `down` of the device or of a group with it, the units of udev) run one at a time (`flock`, `/run/lock/mcloud-device-<id>.lock`): one waits for up to 30 minutes for another, a group takes its devices one by one.
- The unit of a connection (`mcloud-device-restart@<id>`, `MCLOUD_DEVICE_EVENT=connect`) keeps the containers of the device when they run and were created for this connection already (the connector after the symlink of udev of the connection appeared, with its USB bus): at a boot `zebrunner-farm start` of the [autostart](#autostart) may take the device while its unit waits for the lock, the containers are created once and the unit succeeds. A container of an earlier connection or boot, a stopped one and `zebrunner-farm restart` of a person are created again as before.
- Whitelisted devices properties are in /usr/local/bin/mcloud-devices.txt, rendered from `config/devices.yml` with the ports of [`DEVICE_PORTS`](#port-pool): one device per line, its fields `key=value` (the keys of `config/devices.yml`) separated by `|`; an empty value is the value by default (`wda_file`, `wda_bundleid`: `WDA_FILE`, `WDA_BUNDLEID` of the settings).
- Usbmuxd service is stopped and masked (disabled).
- Wireless, emulator and proxy devices have no udev rules: `zebrunner-farm start` creates their containers.
- Android emulators (`android-sim`) are started outside the farm (e.g. an AVD, Genymotion, a container Android): set `address` to their adb address reachable from the docker network; appium gets `DEVICE_CONNECTION=android-sim` (a `default` device is a phone).
- The containers of all the devices after a reboot: with `AUTOSTART: true` (the answer of `./zebrunner.sh setup`, yes by default) the deploy installs and enables the systemd unit `mcloud-farm.service`, see [Autostart](#autostart).
- [Optional] Increased `fs.inotify.max_user_instances` to workaround [#328](https://github.com/zebrunner/mcloud-agent/issues/328)
  > `sudo sysctl fs.inotify.max_user_instances=2048`

### Mac OS

- update `config/settings.yml` and `config/devices.yml` files according to the obligatory/optional comments inside (see [Settings](#settings)).
  > Register all whitelisted Android and iOS devices (phones, tablets, TVs or simulators) with their udids and connections!
  > The deploy validates the devices: obligatory settings, the characters of the ids, names and locations (letters, digits, `_`, `.`, `-`), unique ids and names, the size of `min_port`-`max_port` (4 ports of an Android device besides `connect_port`), the connections, host ports (`appium_port`, `min_port`-`max_port`, `connect_port`, `wda_port` and `mjpeg_port` of the iOS simulators, `adb_port` of the USB Android devices) not shared by devices. With [`DEVICE_PORTS`](#port-pool) the ports left out are taken from that range.
- Run ansible-playbook script to download the required components (the connector of the platforms of the registered devices only) and set up launchd agents:

  ```bash
  ./zebrunner.sh ansible
  ```

  > To deploy again without the download of the images, e.g. after a change of `config/devices.yml`, use the command below. It runs the whole role of the OS (the checks, `zebrunner-farm` and its settings, the list of the devices, the launch agents) and keeps the running containers of the devices: `zebrunner-farm restart <devices>` creates them with the new settings.

  ```bash
  ./zebrunner.sh ansible devices
  ```

  > The arguments after `ansible` or `ansible devices` are passed to ansible-playbook, e.g. `-vvv`; a run that changes nothing (`--check`, `--syntax-check`, `--list-tasks`) does not offer to remove the running containers. The agent is deployed for the user who runs `./zebrunner.sh` (the inventory `hosts` connects locally, the files and the launch agents are of its `USER` and `HOME`), so `--user` has no effect: run it as that user. The sudo password is asked interactively: do not pass it in the command line, where it stays in the shell history and is visible in the processes list.

  ```bash
  ./zebrunner.sh ansible devices -vvv
  ```

- Devices management script is deployed to /usr/local/bin/zebrunner-farm (the same script on Linux and macOS), its settings to /usr/local/etc/zebrunner-farm.env (see [Settings](#settings)).
- The containers run on the platform of the Mac, arm64 on Apple Silicon (the STF provider of an iOS simulator hangs under emulation, the other ones are slower), but appium: its image is `linux/amd64` only (see [appium](https://github.com/zebrunner/appium#limitations)), emulated by Docker Desktop with Rosetta 2 on Apple Silicon.
- Whitelisted devices properties are in /usr/local/bin/mcloud-devices.txt, rendered from `config/devices.yml` with the ports of [`DEVICE_PORTS`](#port-pool): one device per line, its fields `key=value` (the keys of `config/devices.yml`) separated by `|`; an empty value is the value by default (`wda_file`, `wda_bundleid`: `WDA_FILE`, `WDA_BUNDLEID` of the settings).
- Deployed and loaded $HOME/Library/LaunchAgents/ZebrunnerUsbmuxd.plist to share usbmuxd into the device containers: socat on localhost of the Mac, on the port of `USBMUXD_SOCKET_ADDRESS` (`host.docker.internal:2222` by default) the containers reach it with
- USB Android devices: deployed and loaded $HOME/Library/LaunchAgents/ZebrunnerAdb.plist, the adb server of the host (`brew install android-platform-tools`) on the port of `ADB_SERVER_SOCKET_ADDRESS` (`host.docker.internal:5037` by default); the connectors take the devices from it, the containers of a USB Android device are created by `zebrunner-farm start` (the devices listener handles iOS only).
- iOS simulators (`ios-sim`): they run as a dedicated user, `SIMULATOR_USER` (`mcloud-sim`), created by the deploy; the ssh key of the agent is generated into `ssh/id_ed25519` of the agent folder and authorized for that user only; the [firewall of the simulators](#firewall-of-the-simulators) (pf, the launch daemon `/Library/LaunchDaemons/com.zebrunner.sim-firewall.plist`) refuses that user the adb server, usbmuxd and the ports of the devices of the host. Turn on Remote Login (System Settings, General, Sharing) for it, see [iOS simulators](#ios-simulators). Set the simulator build of WebDriverAgent (`WDA_SIMULATOR_FILE` or `wda_file` of the device), e.g. `WebDriverAgentRunner-Build-Sim-arm64.zip` of [appium/WebDriverAgent](https://github.com/appium/WebDriverAgent/releases).
- Deployed $HOME/Library/LaunchAgents/ZebrunnerDevicesListener.plist to load and manage iOS devices connect/disconnect automatically: the devices listener (/usr/local/bin/zebrunner-device-listener and usbmuxd_watch) restarts the containers of a connected USB device and removes them on disconnect, devices reachable over Wi-Fi only are not handled by it.
- Log rotation of the devices listener log is set up in /etc/newsyslog.d/zebrunner-mcloud.conf.
- Run `zebrunner-farm start` to create the containers of the connected devices and to load the devices listener (otherwise it is loaded on the next login only).
- The containers of all the devices at the login: with `AUTOSTART: true` (the answer of `./zebrunner.sh setup`, yes by default) the deploy installs the launch agent `~/Library/LaunchAgents/ZebrunnerFarmStart.plist` (not loaded at the deploy), see [Autostart](#autostart).

## Agent management

`./zebrunner.sh` without arguments (or `help`, `--help`, `-h`) lists its commands, grouped by stage: set up, operate, maintain, help. `./zebrunner.sh help <command>` (or `./zebrunner.sh <command> --help`, `-h`) shows the usage, the description and the options of a command without running it: `-h` or `--help` anywhere in the arguments of a command shows its help, so `./zebrunner.sh ansible --check --help` deploys nothing (`ansible-playbook --help` shows the options of ansible-playbook). An unknown command is an error with the closest commands (`Did you mean: status?`) and the usage on stderr, its exit code is 2. Its output has the terminal style of every MCloud repository (`patch/ui.sh`, [CONVENTIONS.md](CONVENTIONS.md#terminal-output)): colors on a terminal only (`NO_COLOR`, `UI_COLOR=always` or `never`), the Unicode glyphs with a UTF-8 locale (`UI_ASCII=true` for ASCII); without a terminal it is plain text. The commands:

- `setup` - prepares the agent: the settings of `config/` from the examples and the question of the [autostart](#autostart) (`AUTOSTART`, yes by default). It changes no shell profile: `zebrunner.sh` knows its folder, `zebrunner-farm` has it in its settings, so `zebrunner-farm ansible` deploys again from any folder; the `ZEBRUNNER_MCLOUD_AGENT_DIR` line of the earlier versions is removed from the profiles.
- `ansible [devices] [arguments]` - deploys the agent, `devices` without the download of the images and keeping the running containers of the devices, the arguments are of ansible-playbook (see [Run ansible playbook](#run-ansible-playbook)).
- `status` - shows the state of the agent components: tools, Rosetta 2 of an Apple Silicon Mac, deployed files, launch agents.
- `backup [-y|--yes]` and `restore` - save the settings of `config/` into the `backup` folder and restore them from it (see [Settings](#settings)); a backup of an earlier version (`vars/main.yml`, `defaults/main.yml`) goes to `config/` with `./zebrunner.sh migrate <its files>`. With `BACKUP_AGE_RECIPIENTS` the backup also writes an encrypted archive of the secrets of this host, see [Encrypted backup](#encrypted-backup); `--yes` skips the question.
- `shutdown` - removes the devices containers, the docker volumes of the agent (`device-*`: the logs and the pair records of the iOS devices, `devimages_cache`, `mcloud-key-volume`: the adb key of the host, so the devices ask to trust the host again after a new setup), the launch agents or udev rules, the deployed files (also the bash completion of `zebrunner-farm` and the scripts of /usr/local/lib/zebrunner-farm), the settings, the ssh key of the simulators (and its authorized keys; the user of the simulators and its simulators are kept: `sudo sysadminctl -deleteUser mcloud-sim` removes them), the [firewall of the simulators](#firewall-of-the-simulators), the [devices watchdog](#devices-watchdog) (and the wireless watchdog of an earlier version), the [pair watchdog](#pair-watchdog) and the state of the watchdogs, the [WireGuard tunnel](#wireguard-tunnel) and the environment variable (asks for confirmation).
- `version` - shows the versions of the agent components: a `NAME: value` line each on stdout (`DEVICE_VERSION: <version>`), the header and the footer on stderr, so `./zebrunner.sh version 2> /dev/null` is the data only.
- `doctor` - checks the host, the settings, the deployment, the network to the MCloud server and the devices, and tells what to fix, see [Doctor](#doctor).
- `join` - enrolls this host in MCloud with the join string of `./zebrunner.sh node-invite` of mcloud, see [Node enrollment](#node-enrollment).
- `migrate [files...]` - moves the settings of an earlier version to `config/`, see [Settings](#settings).
- `autostart [status|enable|disable]` - the containers of the devices after a reboot (`AUTOSTART` of the settings, offered by `setup`), see [Autostart](#autostart).
- `mdm <status|enroll|release|supervise> [devices...] [options]` - the devices in the MDM of MCloud, see [MDM](#mdm).
- `help [command]` - the commands, or the help of a command.
- `completion bash|zsh` - the completion of the shell, see [Completion](#completion).

### Completion

`./zebrunner.sh` and `zebrunner-farm` complete their commands, the actions (`mdm status|enroll|release|supervise`, `autostart status|enable|disable`), the options (`--help`, `-x`, `--uninstall`, the options of ansible-playbook after `./zebrunner.sh ansible -`) and the devices of this host (their udids and names, the groups `ios`, `android`, `usb`, ...) with the TAB key of bash and zsh; the arguments of `migrate` are files. The devices are the deployed ones (the list of `zebrunner-farm`), before the first deploy the ones of `config/devices.yml`.

- bash, `./zebrunner.sh`: add to `~/.bashrc` (`./zebrunner.sh help completion` prints the line with the folder of the agent):

  ```bash
  eval "$(/path/to/mcloud-agent/zebrunner.sh completion bash)"
  ```

- bash, `zebrunner-farm`: the deploy (`./zebrunner.sh ansible`) installs the completion for every user of the host: `/etc/bash_completion.d/zebrunner-farm` on Linux, `$(brew --prefix)/etc/bash_completion.d/zebrunner-farm` on macOS with Homebrew. bash-completion loads it (`apt install bash-completion`, `brew install bash-completion` and its line in `~/.bash_profile`); without the folder of bash-completion the deploy installs nothing. It completes `./zebrunner.sh` too. `./zebrunner.sh shutdown` removes it.
- zsh (both, through `bashcompinit`): add to `~/.zshrc`, after `compinit` when it has one:

  ```bash
  eval "$(zebrunner-farm completion zsh)"
  ```

  or `eval "$(/path/to/mcloud-agent/zebrunner.sh completion zsh)"`.

The completion is safe at any folder: it runs only a `zebrunner.sh` (or `zebrunner-farm`) of the current user or of root that the group and the others cannot write, so a TAB in a strange folder does not run its `zebrunner.sh`; and `<program> __complete <index> <words...>`, the question of the completion, answers at once and changes nothing: no docker, no network, no file written, no question, no secret printed ([CONVENTIONS.md](CONVENTIONS.md#completion)).

### Autostart

After a reboot the USB devices are started by udev (Linux) and by the devices listener at the login (iOS of macOS); the containers of the other devices (wireless, emulators, proxy; the USB Android devices and the simulators of macOS) stay stopped: docker stopped them at the shutdown (exit `0`, their restart policy does not start them again) and `zebrunner-farm start` starts them. The autostart runs `zebrunner-farm start --quiet` once after the boot: the stopped containers are started, the running ones kept, the missing ones created; on Linux the commands of a device wait for each other (see [Linux OS](#linux-os)), so the autostart and the units of udev of the same device do not change its containers together.

- `./zebrunner.sh setup` asks `Start the containers of the devices after a boot (autostart)? [Y/n]`: yes by default (Enter keeps an earlier `AUTOSTART: false` of the settings; without a terminal the default is taken, nothing waits). The answer is `AUTOSTART: true` or `false` of `config/settings.yml`; the deploy applies it, nothing starts at the deploy:

  | `AUTOSTART` | The deploy |
  | --- | --- |
  | `true` (the example settings, the default answer) | installs the autostart |
  | `false` | removes the autostart (the running containers keep running) |
  | empty or missing (a `config/settings.yml` of an earlier version) | keeps the autostart as it is: one of `./zebrunner.sh autostart enable` keeps working |

  - Linux: the systemd unit `/etc/systemd/system/mcloud-farm.service` (`roles/common/files/mcloud-farm.service`, enabled with `systemctl enable`), it runs `zebrunner-farm start --quiet` once after docker (and the [WireGuard tunnel](#wireguard-tunnel) when there is one) at the boot; its log: `journalctl -u mcloud-farm`;
  - macOS: the launch agent `~/Library/LaunchAgents/ZebrunnerFarmStart.plist` of the user (`roles/common/templates/ZebrunnerFarmStart.plist`, no sudo, loaded at the next login, not at the deploy), at the login it waits for Docker Desktop and, when it is on, for the [WireGuard tunnel](#wireguard-tunnel) (10 minutes at most: let Docker Desktop start at the login) and runs `zebrunner-farm start --quiet` once; its log: `logs/autostart.log` of the agent folder. A Mac starts it at the login of the user of the deploy only: turn on the automatic login of that user for a farm that reboots unattended.
- `./zebrunner.sh autostart` shows whether it is on and the `AUTOSTART` the next deploy applies.
- `./zebrunner.sh autostart enable` tells what it adds, shows the content of the file (the one of the deploy) and asks first (No by default); then it writes `AUTOSTART: true`, so the next deploy keeps it; nothing starts at once.
- `./zebrunner.sh autostart disable` tells what it removes and asks first, then writes `AUTOSTART: false`; the running containers keep running. `./zebrunner.sh shutdown` removes it too.
- `./zebrunner.sh doctor` tells whether it is on, warns when it is off and devices of this host stay stopped after a reboot (their names), and when `AUTOSTART` differs from the host (the next deploy changes it).

### Devices watchdog

The containers of a device run with `--restart on-failure:<RESTARTS_LIMIT>` (`50`), and some of them stop with the exit code `0` on purpose ([CONVENTIONS.md](CONVENTIONS.md#exit-codes)): a device dropped out of STF and the grid without a notice when one of its containers stopped while the device was still connected. Docker never resets the restarts of a container while it lives, so the failures of weeks (a restart of the hub, a crash of WebDriverAgent, an unhealthy adb) add up and the failure after `RESTARTS_LIMIT` stops it for good; mcloud-device exits with `0` when STF stays unreachable for about 15 minutes (a maintenance of the server: on every device host at once); a wireless iOS connector stops after `DEVICE_UNAVAILABLE_TIMEOUT` (see [Wireless devices](#wireless-devices)), and udev starts no wireless device. The deploy of a host with devices adds a watchdog that starts them again:

- Linux: the timer `mcloud-devices-watchdog.timer` (`/etc/systemd/system/`, enabled) runs `mcloud-devices-watchdog.service` (`zebrunner-farm __devices-watchdog`) every `DEVICES_WATCHDOG_INTERVAL` seconds after its last run (`300` by default) and after the boot; its log: `journalctl -u mcloud-devices-watchdog`.
- macOS: the launch agent `~/Library/LaunchAgents/ZebrunnerDevicesWatchdog.plist` of the user (`StartInterval`); its log: `logs/devices-watchdog.log` of the agent folder (rotated by newsyslog as the log of the devices listener).
- Each run checks the connected devices of the host: a USB device that is plugged in (the symlink of udev on Linux, `ioreg` on macOS) and every wireless device, emulator, simulator and proxy. A device whose connector container exists and that has a container that exited (`exited`, `created`, `dead`) or a missing one (the uploader only with `S3_BUCKET`) is started with `zebrunner-farm start --quiet`: the stopped containers are started (`docker start` resets their restarts, so a container that reached `RESTARTS_LIMIT` gets all of them again), the missing ones created, the running ones kept. The log tells every such container first, e.g. `warn Pixel_7: device-Pixel_7-<udid>-appium exited (exit code 1, 50 restarts: RESTARTS_LIMIT reached)` or `warn Pixel_7: device-Pixel_7-<udid>-stf is missing`; nothing to start is one line.
- A device stays as it is when it is disconnected (udev and the devices listener create its containers when it is plugged in), when its connector container does not exist (not started yet, or removed by `zebrunner-farm down`), when docker is restarting its connector and when it was stopped on purpose:
  - `zebrunner-farm stop`, `down` and `restart` mark the device before they change its containers, `start` (and the start of `restart`) removes the mark: `/run/lock/mcloud-device-<udid>.stopped` on Linux (shared by root and the users of docker, cleared by a reboot: udev starts the plugged devices then), `~/Library/Application Support/zebrunner-farm/stopped/` on macOS. `start` warns when it cannot remove the mark of another user (`sudo zebrunner-farm stop`): `sudo rm -f <the mark>`;
  - `docker stop` and the stop of docker at a shutdown of the host make the connector log `Stopped. Exiting!`, so the watchdog does not start the devices after a reboot: that is the [autostart](#autostart).
- The start checks every device again under the lock of the device (Linux, see [Linux OS](#linux-os)): a `stop` or a `down` of a person while the watchdog runs wins, the device is `kept as it is`.
- `zebrunner-farm status` shows the last run under the devices, e.g. `devices watchdog - 4m 10s ago - started: Pixel_7` (`nothing to start`; `failed: <devices>` and `kept as they are: <devices>`). A device that fails to start fails the run (`systemctl --failed` on Linux); the [metrics](#metrics) count the exits of the containers (`mcloud_device_container_exits_total`) for the alerts.
- A running container that is `unhealthy` is not restarted: the health checks tell the state of a device, docker does not act on them.
- `DEVICES_WATCHDOG_INTERVAL: 0` (or a host without devices) removes the timer or the launch agent at the next `./zebrunner.sh ansible`; `./zebrunner.sh shutdown` removes it too. It replaces the wireless watchdog of the earlier versions (the wireless devices only): the deploy removes its timer `mcloud-wireless-watchdog.timer` or its launch agent `ZebrunnerWirelessWatchdog.plist`, and `WIRELESS_WATCHDOG_INTERVAL` of their settings is taken without `DEVICES_WATCHDOG_INTERVAL`.

### Pair watchdog

The lockdown of an iOS device may stop accepting the pair record of the host (`InvalidHostID`, e.g. after the date of the device jumped ahead, or after the MDM command `ClearPasscode`): WebDriverAgent keeps working, but every Appium session fails. The connector ([mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector)) checks lockdown periodically (its `LOCKDOWN_CHECK_INTERVAL`, `300` seconds by default); when lockdown refuses the pair record it writes the reason (one line, e.g. `InvalidHostID`) into `/run/mcloud/lockdown-refused` of its container and its healthcheck fails, so the device is not offered. While refused it checks lockdown every 30 seconds, and it removes the file (and backs up the new pair record) once lockdown works again. The connector keeps no supervision identity: the host pairs the device again. The deploy of a host with iOS devices (`usb` or `wireless`) adds a watchdog for it:

- Linux: the timer `mcloud-pair-watchdog.timer` (`/etc/systemd/system/`, enabled) runs `mcloud-pair-watchdog.service` (`zebrunner-farm __pair-watchdog`) every `PAIR_WATCHDOG_INTERVAL` seconds after its last run (`300` by default) and after the boot; its log: `journalctl -u mcloud-pair-watchdog`.
- macOS: the launch agent `~/Library/LaunchAgents/ZebrunnerPairWatchdog.plist` of the user (`StartInterval`); its log: `logs/pair-watchdog.log` of the agent folder (rotated by newsyslog as the log of the devices listener).
- Each run reads `/run/mcloud/lockdown-refused` of the running connector of every iOS device of the host (`docker exec`, one per connector; the simulators and the proxied WebDriverAgents have no lockdown). Nothing refused is one line of the log.
- A USB device of a Linux host with the supervision identity of the [MDM](#mdm) (`MDM_SUPERVISION_P12`, readable, and `MDM_SUPERVISION_P12_PASSWORD`) is paired again in its running connector: the identity is streamed on the stdin of `docker exec -i` into a temporary file of mode 600 of the container, removed right after; the password goes in `P12_PASSWORD` of the exec, taken from the environment of the docker client (never an argument of a process); `ios pair --p12file=<file> --udid=<udid>`, then `ios info --udid=<udid>` checks that lockdown accepts the new record. The log: `warn The device '<name>' (<udid>) forgot this host (InvalidHostID); paired again with the supervision identity`, or `FAIL ... pairing with the supervision identity failed: <the last lines of go-ios>`. The connector sees the working lockdown within 30 seconds, without a restart. A supervised device pairs with the identity without a dialog; a device that refuses it is not paired in a loop: one try per device every `PAIR_REPAIR_INTERVAL` seconds at most (`3600` by default; the time of the last try is kept in `/var/lib/zebrunner-farm/pair-watchdog/`, so the restarts of the timer and of the host do not reset it).
- Otherwise the log tells once per refusal (until the connector removes the file) what a person does: `P12_PASSWORD=... ios pair --p12file=<supervision.p12> --udid=<udid>` in the connector of the device (`zebrunner-farm shell <device> connector`), or Trust on the device when it is not supervised. That is the case of a host without the identity, of a wireless device (it pairs over USB only), and of every macOS host: there the connector uses the pair record of usbmuxd of the Mac, whose pairing again by the watchdog is not verified, so macOS does not try it (its state: `~/Library/Application Support/zebrunner-farm/pair-watchdog/`).
- `PAIR_WATCHDOG_INTERVAL: 0` (or a host without iOS devices) removes the timer or the launch agent at the next `./zebrunner.sh ansible`; `./zebrunner.sh shutdown` removes it and its state too.

### WireGuard tunnel

MCloud can keep all the flows between it and its device hosts in a WireGuard tunnel (`NODES_WIREGUARD=true` of [mcloud](https://github.com/zebrunner/mcloud), off by default; it needs the WireGuard counterparts of mcloud and STF): ZeroMQ, the grid registration, the grid to Appium, the screens and the remote debug of the adb relay. MCloud then publishes its ports of the nodes (4446, 7250, 7270) on its address in the tunnel only, and this host publishes the ports of its devices (`appium_port`, `min_port`-`max_port`, `connect_port`) on its address in the tunnel only: no device port is open on the other networks of the host. The users (STF, `PUBLIC_IP`), `MCLOUD_URL` of the join (HTTPS, pinned) and the iOS devices to the MDM stay on the public network.

- The administrator of MCloud invites the host without an address (`./zebrunner.sh node-invite <label>`): MCloud gives it an address of its WireGuard network (`NODES_WG_NETWORK`, `10.234.0.0/24` by default, MCloud is the first one). `./zebrunner.sh join` sends the public key of a new WireGuard key pair of the host (made in Python as the CURVE key, the private key never leaves the host) and writes the answer:

  | Setting | Value |
  | --- | --- |
  | `WG_ENABLED` | `true`; `false` (the default) or missing: no tunnel, nothing of this section is deployed |
  | `WG_PRIVATE_KEY` | the private WireGuard key of this host (a secret: `config/settings.yml` is mode 600, the config of wg-quick root only) |
  | `WG_ADDRESS` | the address of this host in the tunnel, also `STF_PROVIDER_HOST` |
  | `WG_SERVER_ADDRESS` | MCloud in the tunnel: `SELENIUM_HUB_HOST` and the host of `STF_PROVIDER_CONNECT_*` |
  | `WG_SERVER_PUBLIC_KEY`, `WG_ENDPOINT` | the public WireGuard key of MCloud and its UDP endpoint (`<host of the join string>:<NODES_WG_PORT>`, 51820 by default): open it in the firewall of MCloud |
  | `WG_NETWORK` | the network of the tunnel |
  | `WG_PERSISTENT_KEEPALIVE` | the keepalive of this host in seconds (25), it keeps the NAT of the host open |

- `./zebrunner.sh ansible` sets up the interface `mcloud-node` (wg-quick, `/etc/wireguard/mcloud-node.conf`, mode 600, root; only `WG_SERVER_ADDRESS/32` goes through it), up at the boot:
  - Linux: `wireguard-tools` of apt, the unit `wg-quick@mcloud-node` enabled and started (a try ends after 90 seconds, it tries again every 10 seconds when it fails, e.g. the name of the endpoint does not resolve yet at the boot), the units of the devices start after it;
  - macOS: `wireguard-tools` and `wireguard-go` of Homebrew (`brew install` as the user), the launch daemon `/Library/LaunchDaemons/com.zebrunner.wireguard.plist` runs `wg-quick up /etc/wireguard/mcloud-node.conf` at the boot (its log: `/var/log/zebrunner-wireguard.log`).
- The boot: the containers of the devices publish their ports on `WG_ADDRESS`, which exists once the interface is up (docker cannot publish a port on an address the host does not have yet), so the deploy orders them:
  - Linux: the drop-in `/etc/systemd/system/docker.service.d/zebrunner-wireguard.conf` starts docker after `wg-quick@mcloud-node` (`Wants=`, `After=`; it applies at the next boot, the deploy does not restart docker), so the containers docker restarts at the boot, the USB devices of udev and the [autostart](#autostart) find the address; docker waits for one try of `wg-quick` (90 seconds at most). When the interface comes up later (a later try), `wg-quick@mcloud-node` starts the unit `mcloud-wireguard-up` (`/etc/systemd/system/mcloud-wireguard-up.service`, its log: `journalctl -u mcloud-wireguard-up`): it runs `zebrunner-farm start` for the devices whose containers docker could not start on `WG_ADDRESS` (their error of docker names the address); the containers stopped by a person and the removed ones stay as they are.
  - macOS: the launch daemon brings the interface up at the boot, Docker Desktop starts at the login of the user, after it: the devices listener and the autostart start the containers then; the autostart also waits for the address. When the tunnel came up after Docker Desktop (no network at the boot), `zebrunner-farm start` starts the devices that failed.
- A node on the MCloud server itself works too (see [Devices on the MCloud server](#devices-on-the-mcloud-server)): its interface is `mcloud-node`, the one of the head is `mcloud`; `WG_SERVER_ADDRESS` is then also a local address of the machine (of the interface of the head).
- Without `WG_ENABLED: true` the deploy stops and removes the tunnel of an earlier deploy (its config, the unit or the launch daemon, the order of docker after it and `mcloud-wireguard-up`; wireguard-tools stays) and changes nothing on a host that never had it.
- `zebrunner-farm` publishes the ports of the devices as `-p <WG_ADDRESS>:<port>:<port>` (the env file of the deploy has `WG_ENABLED` and `WG_ADDRESS`); a change needs `./zebrunner.sh ansible` and `zebrunner-farm restart`. The interface must be up first: docker cannot publish a port on an address the host does not have (see the boot above).
- `./zebrunner.sh doctor` checks the tunnel: the interface is up with `WG_ADDRESS`, the last handshake with MCloud is less than 3 minutes old (`wg show` needs root: with sudo without a password only, otherwise it tells to run `sudo wg show`), mcloud-grid answers at `WG_SERVER_ADDRESS`, `STF_PROVIDER_HOST` is `WG_ADDRESS`. Before the first deploy (after `./zebrunner.sh join`: no unit `wg-quick@mcloud-node` of the deploy on Linux, no launch daemon `com.zebrunner.wireguard` on macOS, no interface) it warns once that the tunnel is not deployed yet (`./zebrunner.sh ansible`) and checks nothing through it: the interface, the handshake, mcloud-grid and the ZeroMQ of STF at `WG_SERVER_ADDRESS`; a deployed tunnel that is down is a problem.
- A new join string of MCloud with the tunnel off turns it off here too (`./zebrunner.sh join`, `./zebrunner.sh ansible`, `zebrunner-farm restart`); `./zebrunner.sh shutdown` removes it.
- Without the tunnel the hub reaches Appium and `stf-proxy` the screens of the devices over plain HTTP at `STF_PROVIDER_HOST`, and the hub token of the host goes with the requests of the hub. So the deploy (`./zebrunner.sh ansible`, `Check the WireGuard tunnel outside a private network`) and doctor fail when `WG_ENABLED` is false and `STF_PROVIDER_HOST` or `SELENIUM_HUB_HOST` (every address of a name, resolved on this host; a name that is not resolved counts as public) is not a private address: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10` (shared address space, e.g. a VPN of carrier-grade NAT), loopback, link-local, IPv6 `::1`, `fe80::/10` and the unique local `fc00::/7`. Turn the tunnel of mcloud on (`NODES_WIREGUARD=true`) and join the host again, or keep the server and the host in one private network. `MCLOUD_ALLOW_PLAINTEXT_NODE: true` in `config/settings.yml` deploys such a host anyway with a warning of the deploy and of doctor: only for a network you trust like a LAN (e.g. a VPN of your own).

### ZeroMQ security

STF of MCloud accepts on its ZeroMQ ports only the enrolled device hosts: the CURVE key of every host is in the registry of MCloud. `./zebrunner.sh join` makes the key of this host (`STF_ZMQ_CURVE_SECRET_KEY`, kept when it is set), sends its public key and writes the public key of the server (`STF_ZMQ_CURVE_SERVER_PUBLIC_KEY`); a revocation of the host on the MCloud server disconnects it. `patch/curve_keygen.py` makes the keys with Python only (X25519 of RFC 7748), the same as `stf curve-keygen`.

### Doctor

`./zebrunner.sh doctor` (or `zebrunner-farm doctor` from any folder) checks the agent and tells what to fix, it changes nothing and prints no secret:

- the host: docker, ansible, python3, lsusb (Linux), Rosetta 2 (Apple Silicon);
- the YAML of `config/settings.yml` and `config/devices.yml`: doctor reads the settings as the playbooks load them (the values by default of the roles, `versions.yml`, `config/settings.yml`), a file that is not valid YAML is a problem;
- the settings of `config/settings.yml`: the ones of `./zebrunner.sh join`, the formats of the token and of the CURVE keys, the file readable by other users, a `roles/.../vars/main.yml` of an earlier version; the devices of `config/devices.yml` with the checks of the deploy (unique ids and names, the obligatory settings, the characters of the ids, names and locations, the size of the port ranges, the host ports, the connections of the OS; the ports of [`DEVICE_PORTS`](#port-pool) assigned as by the deploy);
- the enrollment: it asks MCloud about this host (`GET /api/v1/nodes/self` of `MCLOUD_URL` with the token, over HTTPS to the pinned TLS key, or for a certificate of a public CA to `PUBLIC_IP` with the CAs of the system, see [TLS of MCloud](#tls-of-mcloud)): enrolled and active (or unknown, revoked), its address in MCloud is `STF_PROVIDER_HOST`, the devices STF knows of it, which of them are bound to it and connected;
- the deployment: the settings of `zebrunner-farm` (`/usr/local/etc/zebrunner-farm.env`) are the ones of this folder and the current ones, also the versions of the images (otherwise `./zebrunner.sh ansible`) and readable by this user only, the scripts of `/usr/local/lib/zebrunner-farm` are the ones of this folder, the containers created with the current `STF_PROVIDER_HOST` (otherwise `zebrunner-farm restart`); the [variables of the containers](#container-variables): their values and sources, a variable the agent owns is a problem, the deployed env files are the ones of the settings; the [autostart](#autostart): on or off, a warning when it is off and devices stay stopped after a reboot or when `AUTOSTART` differs from the host;
- the [WireGuard tunnel](#wireguard-tunnel) with `WG_ENABLED: true`: the interface `mcloud-node` up with `WG_ADDRESS`, a handshake with MCloud within 3 minutes (`wg show` needs root: sudo without a password, otherwise reported as not checked), mcloud-grid answers at `WG_SERVER_ADDRESS`, `STF_PROVIDER_HOST` is `WG_ADDRESS`; before the first deploy one warning that the tunnel is not deployed yet, and the checks through it (also mcloud-grid and the ZeroMQ triproxies of the network below) wait for `./zebrunner.sh ansible`;
- the network: the name resolution and the ports of `PUBLIC_IP`, mcloud-grid and the ZeroMQ triproxies; `STF_PROVIDER_HOST` is an address of this host, or a public address of a NAT while the MCloud server is in the network of this host (see [Device hosts in a private network](#device-hosts-in-a-private-network)); without the tunnel `STF_PROVIDER_HOST` and `SELENIUM_HUB_HOST` are private addresses (a problem otherwise, a warning with `MCLOUD_ALLOW_PLAINTEXT_NODE: true`, see [WireGuard tunnel](#wireguard-tunnel)) and Appium registers with the grid over TLS (a warning with `GRID_TLS: false` or an http `PUBLIC_IP_PROTOCOL`, see [Grid registration](#grid-registration)); MCloud on this machine and the devices using its ports (see [Devices on the MCloud server](#devices-on-the-mcloud-server));
- the remote debug: with `REMOTE_CONNECT_HOST` the adb relay of mcloud accepts the remote debug ports of the Android devices (printed), and `STF_CONNECT_PROXY_FROM` is set (or the WireGuard tunnel is on) for the allowlist; on macOS the allowlist needs `STF_CONNECT_ALLOW` (see [Remote debug](#remote-debug));
- the devices: their containers, the refused grid registrations of Appium and the refused CURVE key in the logs of the last 30 minutes; a refused registration that a later one of the same Appium follows (`Appium is registered with the grid <hub URL> after N failed attempts`, e.g. the first attempt of a start before STF binds the device) is not reported.
- the [iOS simulators](#ios-simulators) (macOS): they run as `SIMULATOR_USER`, not as the user of the deploy, that user exists, and its `xcrun simctl` over the ssh key of the simulators knows the simulators of the devices; the [firewall of the simulators](#firewall-of-the-simulators) is deployed and on: over the ssh key that user reaches neither the relay of usbmuxd and the adb server that the user of the deploy reaches, nor the socket of usbmuxd (a warning otherwise).
- the USB (Linux): the USB devices of the farm that are not on USB, with their last port (see [USB map](#usb-map)), and the USB ports that flapped in the last 7 days, a warning each with the verdict, see [USB stability](#usb-stability).

The MCloud server checks a host too: `./zebrunner.sh nodes check <label>` of [mcloud](https://github.com/zebrunner/mcloud#nodes) shows its record, its devices and whether the server reaches their screens.

Every check is a line: a green, amber or red dot on a terminal (`ok`, `warn`, `FAIL` without colors), a muted circle (`info`) for a fact, and `fix` under a problem; the last lines count them (`12 ok, 1 warn, 0 fail` without colors) and tell what to do. It exits with `1` when a check fails.

### TLS of MCloud

The containers of STF of the devices talk to MCloud over https (`PUBLIC_IP`, the storage and the API) and verify its certificate. The deploy (`patch/tlstrust.py`) finds which one they trust:

- a certificate of a public CA valid for `PUBLIC_IP`: nothing to do, the containers trust it already;
- otherwise (a self-signed certificate): the certificates the server sends, only when their key is the pinned one of the join string (`MCLOUD_TLS_PIN`) and they are valid for `PUBLIC_IP`; `zebrunner-farm` passes them to the containers in `MCLOUD_CA_PEM` (`NODE_EXTRA_CA_CERTS` of mcloud-device);
- another key, a certificate of another name or no server: the deploy stops with the reason. Use the name or the address of the certificate in `PUBLIC_IP`; for a self-signed certificate of another name only, `STF_TLS_INSECURE: true` of `config/settings.yml` turns the verification of the chain and the name off (`NODE_TLS_REJECT_UNAUTHORIZED=0`). The deploy reports it and `./zebrunner.sh doctor` fails with it, unless `STF_TLS_INSECURE_ACKNOWLEDGED: true` acknowledges it (a warning then).

The pin of the TLS key (`STF_TLS_PIN: true`, the default) is for a self-signed or private-CA certificate only; the deploy decides it with the check above (`MCLOUD_TLS_PUBLIC` and `STF_TLS_PINNED` of `/usr/local/etc/zebrunner-farm.env`):

- a certificate of a public CA valid for `PUBLIC_IP` (the CAs of the system verify the chain and the name): no pin. The containers of STF verify it as any https client; the enrollment check of `./zebrunner.sh doctor` and `./zebrunner.sh mdm` call `https://<PUBLIC_IP>:<PUBLIC_IP_PORT>` on the address of `MCLOUD_URL` (`curl --connect-to`) with the CAs of the system and the name `PUBLIC_IP`, never without a verification. A renewal with a new key (e.g. Let's Encrypt) keeps the nodes working without a new join string. The deploy and `./zebrunner.sh doctor` tell it: `public certificate, TLS pin not used`;
- a self-signed or private-CA certificate, or `STF_TLS_INSECURE` (the containers verify no chain and no name then): doctor and mdm call `MCLOUD_URL` with the pinned key only (`curl --pinnedpubkey`), and `zebrunner-farm` passes `MCLOUD_TLS_PIN` to the containers of STF. STF sends the node token to the storage of MCloud only over a connection whose server proved the pinned key in the TLS handshake: its chain, its name and `NODE_TLS_REJECT_UNAUTHORIZED` do not count then. This covers the uploads of the screenshots and the files and the downloads of the apps to install. Any other certificate of the private CA of a pinned chain, or a man in the middle with `STF_TLS_INSECURE`, does not get the token. Another key stops the deploy with the reason (with `STF_TLS_INSECURE` only the key is checked), and `./zebrunner.sh doctor` fails.

`STF_TLS_PIN: false` turns the pin of the containers of STF off (doctor and mdm keep the pin for a self-signed certificate, the only trust they have for it): the containers trust the pinned chain of a self-signed certificate as a CA (`MCLOUD_CA_PEM`) and the public CAs, `./zebrunner.sh doctor` warns for a self-signed certificate. Without a pin (a host that did not join), or with plain http, nothing changes. The pin needs mcloud-device with the STF of the pin (`MCLOUD_TLS_PIN` of [zebrunner/stf](https://github.com/zebrunner/stf/blob/develop/ZEBRUNNER.md#storage)); an earlier image ignores the variable.

Appium of the devices sends the node token to `STF_API_URL` (the device updates, see [zebrunner/appium](https://github.com/zebrunner/appium#stf)) with the same trust: `zebrunner-farm` passes it `MCLOUD_TLS_PIN` when the containers of STF get it (its requests to STF go to the pinned key only; an http `STF_API_URL` is refused then, use the https URL of MCloud), `MCLOUD_CA_PEM`, and `STF_TLS_INSECURE=true` instead of `NODE_TLS_REJECT_UNAUTHORIZED=0`: only its requests to STF skip the verification, its downloads of the apps keep it. An earlier appium image ignores these variables.

`./zebrunner.sh doctor` runs the same checks and warns when the certificate of MCloud changed between a public and a self-signed one since the deploy (`./zebrunner.sh ansible` and `zebrunner-farm restart` decide the pin again). A new certificate of MCloud: a public one needs nothing, a new self-signed one with the same key `./zebrunner.sh ansible` and `zebrunner-farm restart`, a new self-signed key a new join string (`./zebrunner.sh join`).

### Device hosts in a private network

Many device hosts without public addresses can work with one MCloud server of their network: the users reach the MCloud server only. The screens go from the browser to stf-proxy of mcloud (`/d/<STF_PROVIDER_HOST>/...`) and from it to the device host, the tests go to mcloud-grid and from it to the Appium node of the device host (`http://<STF_PROVIDER_HOST>:<appium_port>`); ZeroMQ, the storage and S3 are connections of the device host to the server.

- Every device host is invited with its address in the network (`./zebrunner.sh node-invite <label> <address>`), which `join` writes as its `STF_PROVIDER_HOST`.
- `PUBLIC_IP` stays the name the users open MCloud with: the device host resolves it to the address of the server in the network (e.g. a line in `/etc/hosts`, the containers resolve the names through the resolver of the host); `STF_PROVIDER_CONNECT_*`, `SELENIUM_HUB_HOST` and `MCLOUD_URL` are on the address of the join string.
- A public address of the router as the address of the invite fails inside the network when the router has no NAT hairpin: mcloud-grid refuses the nodes (Appium logs the registration `500` with `Node http://... is not reachable from the hub`) and the screens stay gray. `./zebrunner.sh doctor` finds it and prints the address to invite the host with.
- The remote debug of STF (`adb connect <host>:<port>`) of an Android device uses its remote debug port: `connect_port` of the device, the second port of `min_port`-`max_port` without it (the first one is the screen, which is never relayed). It goes through the adb relay of mcloud: set `REMOTE_CONNECT_HOST` to the public name of MCloud and `STF_CONNECT_PROXY_FROM` to the address of the MCloud server as this host sees it (see [Remote debug](#remote-debug)), and turn on `ADB_RELAY=true` in `.env` of mcloud, the relay takes the remote debug ports of the devices of the enrolled hosts from STF; `ADB_RELAY_PORTS` of mcloud limits them to the range opened in its firewall, so keep the `connect_port` of all the device hosts in one range, unique among the hosts (see [mcloud](https://github.com/zebrunner/mcloud#readme)). Without the relay only the users of the network reach `adb connect <STF_PROVIDER_HOST>:<port>`.
- `./zebrunner.sh doctor` checks the relay on the remote debug port of the first deployed Android device and prints the remote debug ports of this host. The remote debug is of the Android devices only.

### Devices on the MCloud server

The devices can be on the MCloud server itself (mcloud and mcloud-agent on one machine):

- `AGENTS_ADDRESS` of `.env` of mcloud is the LAN address of the machine, so is the address of the invite (`./zebrunner.sh node-invite <label> <LAN address>`): not `127.0.0.1` or `localhost`, which the containers of mcloud cannot reach the devices with (MCloud refuses them);
- the devices share the `infra` network with mcloud and reach the published ports of MCloud on that address;
- the ports of the devices (`appium_port`, `min_port`-`max_port`, `connect_port`) are not the ports of MCloud: its HTTPS port (`STF_PORT`), 4446 (mcloud-grid), 7160, 7250, 7260, 7270 (the triproxies of STF) and the remote debug ports of the adb relay (`ADB_RELAY_PORTS` of mcloud); `./zebrunner.sh doctor` reports the collisions with the HTTPS port, the hub and the triproxies, not with `ADB_RELAY_PORTS`, which it does not know: keep them out of the ranges of the devices of this machine while the relay listens on every address.
- with the [WireGuard tunnel](#wireguard-tunnel) the ports of the devices are on the address of this host in the tunnel only: with `ADB_RELAY_ADDRESSES` of mcloud (the addresses the users reach, e.g. the LAN address) the relay listens on the same ports there, so `connect_port` of the Android devices goes into `ADB_RELAY_PORTS` and `REMOTE_CONNECT_HOST` is the public name of MCloud as on the other hosts; `zebrunner-farm` adds the gateway of the docker network of the device to `STF_CONNECT_PROXY_FROM` by itself (see [Remote debug](#remote-debug)).

### Port pool

Every device takes host ports: `appium_port` (the grid reaches Appium), `min_port`-`max_port` (STF: the screen, the remote debug and the ports of Android) and on macOS `adb_port` of a USB Android device and `wda_port`, `mjpeg_port` of an iOS simulator. They are the settings of the device in `config/devices.yml`, or the deploy takes them from `DEVICE_PORTS` of `config/settings.yml`:

```yaml
DEVICE_PORTS: 7400-7999
```

- A device without `appium_port`, `min_port` and `max_port` takes 6 consecutive ports of the range: `appium_port`, then `min_port`-`max_port` (5 ports: the screen, `connect_port` and the 4 ports STF of Android needs besides it). On macOS a USB Android device without `adb_port` and an iOS simulator without `wda_port` (and `mjpeg_port`) take them from the end of the range. A device with only some of `appium_port`, `min_port`, `max_port` is invalid.
- The ports a device has in `config/devices.yml` stay its own, also out of the range; the pool never gives them to another device. `connect_port` is not taken from the pool: the second port of `min_port`-`max_port` by default.
- A device keeps the ports of its last deploy (`/usr/local/bin/mcloud-devices.txt`, its running containers have them) while they are in the range and no device of `config/devices.yml` takes them: adding, removing or reordering the devices changes no port of the others. The other devices take the first free ports. The deploy prints the ports it gives; when the ports of a deployed device change (e.g. its earlier ports are out of a new range), its running containers keep the earlier ones until `zebrunner-farm restart <device>`.
- `./zebrunner.sh doctor` checks the devices with the ports the deploy would give; `zebrunner-farm` and `doctor` read the deployed ports of `/usr/local/bin/mcloud-devices.txt`.
- Keep the range out of the ports of MCloud on the same machine (see [Devices on the MCloud server](#devices-on-the-mcloud-server)), open it in the firewall between the MCloud server and this host, and with the adb relay of mcloud give every host a range of its own inside `ADB_RELAY_PORTS`: the remote debug ports are unique among the hosts (see [Device hosts in a private network](#device-hosts-in-a-private-network)).
- Without `DEVICE_PORTS` (the default) every device has its ports in `config/devices.yml`, as before.

### Grid registration

The Appium node of a device registers in mcloud-grid with the token of this host (`MCLOUD_NODE_TOKEN`, passed to appium as `NODE_REGISTRATION_TOKEN`): the hub accepts it only when STF knows the token of an active host whose address is the host of the node url (`STF_PROVIDER_HOST`) and checks it again every minute, see [mcloud-grid](https://github.com/zebrunner/mcloud-grid#node-registration). A revoked host is unregistered. The node token is the credential of the host for STF, the storage and the MDM too, so:

- Without the [WireGuard tunnel](#wireguard-tunnel) Appium registers over the TLS of MCloud: `zebrunner-farm` passes `SELENIUM_PROTOCOL=https`, `SELENIUM_HOST=<PUBLIC_IP>` and `SELENIUM_PORT=<PUBLIC_IP_PORT>` (the https server of MCloud, `stf-proxy` passes `/grid/register` on to the grid) with the TLS trust of the containers of STF (`MCLOUD_TLS_PIN`, `MCLOUD_CA_PEM`, `STF_TLS_INSECURE`, see [TLS of MCloud](#tls-of-mcloud)): a server without the pinned key gets nothing. In the tunnel it registers on `SELENIUM_HUB_HOST:SELENIUM_HUB_PORT` (the grid of the join string), the tunnel encrypts it.
- The hub answers with the hub token of this host (an HMAC of the node token with a secret of the hub) and sends that one to Appium with its requests, never the node token: Appium answers only the hub token and its own container, see [zebrunner/appium](https://github.com/zebrunner/appium#selenium-grid-mcloud-grid).
- Without the tunnel the hub reaches Appium over plain HTTP at `STF_PROVIDER_HOST`, so the deploy needs a private network (see [WireGuard tunnel](#wireguard-tunnel)); `zebrunner-farm` publishes the Appium port of a device on `STF_PROVIDER_HOST` only when it is an address of this host (Linux; on every address of the host behind a NAT and with Docker Desktop of macOS). At a boot before that address is up the Appium containers do not start: the [autostart](#autostart) and the units of the USB devices start them.
- `GRID_TLS: false` in `config/settings.yml` registers in plaintext on `SELENIUM_HUB_HOST:SELENIUM_HUB_PORT` as before: deprecated, only for the server of an earlier MCloud (an earlier `stf-proxy` answers the registration over TLS with `404`, Appium logs `MCloud does not take the registration of the nodes over TLS`), doctor warns about it. Update the MCloud server first, then the hosts: a host of this release with a server of the earlier one does not register until the server is updated or `GRID_TLS: false` is set.

### Docker network

Every device has a docker network of its own (`DEVICE_NETWORK_ISOLATION: true`, the default), named as its containers and its volume (`device-<name>-<udid>`): its connector, stf, appium and uploader are on it and on no other network. The ports of a connector are open to its network without authentication (the adb server of an Android device; usbmuxd `2222`, WebDriverAgent and MJPEG, the go-ios tunnel API and port of an iOS device, [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector#network)), as are the screen broadcast (`2223`) and VNC of its stf container: with a network per device only the containers of that device reach them, not the containers of the other devices, of mcloud on the same machine or of other projects. The containers reach MCloud by its published ports (`PUBLIC_IP`, `SELENIUM_HUB_HOST`, the triproxies), and the internet through the NAT of docker, as before.

- `zebrunner-farm start` creates the network of a device with a free `/28` of `DEVICE_NETWORK_SUBNETS` (`10.233.0.0/16` by default, 4096 devices; a subnet of another docker network is skipped), not of the address pools of docker, which give about 30 networks and may overlap the networks of the sites. Set another range when `10.233.0.0/16` is routed in your network. `zebrunner-farm down` removes the network.
- The networks are created one at a time on a Linux host (`flock`, `/run/lock/mcloud-device-networks.lock`, held for the choice of the subnet and the creation only): at a boot the units of udev of the USB devices and the [autostart](#autostart) start the devices at the same moment, and two of them would pick the same free subnet. A subnet docker refuses as overlapping (`Pool overlaps with other one on this address space`: another tool created a network meanwhile, macOS has no lock) is not tried again, the next free one is (10 subnets at most).
- The container of the emulator or the simulator of an `android-sim` or `proxy` device, when the host of its `address` is a container of this host (e.g. `mcloud-dummy` of `mcloud-dummy:15555`), joins the network of the device.
- A network costs a Linux bridge and a few rules of docker: hundreds of devices on a host are fine.
- The other services the containers use, e.g. `S3_ENDPOINT` of the uploader (a MinIO on this host), are reached by an address and a published port, as MCloud: a name of a container of `STF_DOCKER_NETWORK` (`http://minio:9000`) does not resolve on the network of a device, the uploads fail.
- `DEVICE_NETWORK_ISOLATION: false`: the containers of all the devices share `STF_DOCKER_NETWORK` (`infra` by default), which is then trusted: attach only the containers of the farm to it.

The peer filter of the connectors (`CONNECTOR_PEER_FILTER: true`, the default): the listeners of a connector can not listen on the loopback only, the stf and appium containers of the device use them on the connector (appium also connects to the adb forwards it makes there). So `zebrunner-farm` gives the connector the names of these two containers on the network of the device (`CONNECTOR_PEERS`) and `NET_ADMIN` (of its own network namespace, a Linux iOS connector has it anyway for go-ncm). The embedded DNS of docker resolves no name of more than 63 characters (a DNS label), and `device-<name>-<udid>-appium` of a long device name is longer (a 25-character UDID leaves 23 characters to the name), so the peers have short aliases on the network: `stf` and `appium` on the network of the device (`CONNECTOR_PEERS=stf,appium`); with `DEVICE_NETWORK_ISOLATION: false` the names of the containers (`CONNECTOR_PEERS=<device>-stf,<device>-appium`), or the aliases `device-<hash of the name>-stf` and `-appium` when they do not fit. The containers of a device made by an earlier version have no aliases: `zebrunner-farm restart <device>` recreates them all. The connector installs a packet filter before any listener starts and drops the new connections of every other host of its networks:

- the docker host and its local users through the gateway of the network of the device;
- an emulator container that joined the network of the device (`android-sim`, the apps under test run there);
- the containers of the other devices with `DEVICE_NETWORK_ISOLATION: false`.

A connector that can not install the filter (no packet filter of the kernel) stops with the reason in its log (`zebrunner-farm logs <device> connector`): `CONNECTOR_PEER_FILTER: false` turns the filter off (every host of the network of the device reaches the connector, the behaviour before). It needs [mcloud-android-connector](https://github.com/zebrunner/mcloud-android-connector#peer-filter) and [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector#peer-filter) with the filter; an earlier image ignores `CONNECTOR_PEERS`.

What the filter can not restrict, on a macOS host: the usbmuxd (socat of `ZebrunnerUsbmuxd`, `USBMUXD_SOCKET_ADDRESS`) and the adb server (`ZebrunnerAdb`, `ADB_SERVER_SOCKET_ADDRESS`) of the host listen on its loopback, and every container of the host reaches them through `host.docker.internal`: Docker Desktop connects them from the loopback of the Mac, so the host does not tell the containers of a device from the others. The usbmuxd of the host has every iOS device paired with the Mac (`ReadPairRecord` gives the pairing keys of each one), the adb server every USB Android device. These containers are the ones of the farm (connector, stf, appium, uploader) and the containers of other projects of the host: run no untrusted container on a macOS device host. A restriction there needs a usbmuxd and an adb server of each device with an authentication of their clients (not available).

The containers of a device created before keep their network until they are created again (`zebrunner-farm down` and `start`; `./zebrunner.sh ansible` asks to remove them before the deploy).

### Memory limits

Every container of a device has a memory limit (`docker run --memory`): a container that grows over it (a leak, a runaway process) is killed by the kernel and started again by its restart policy (`RESTARTS_LIMIT`), alone. Without a limit a node of many devices (four containers each) shares the memory of the host with no bounds, and the OOM killer of the host picks any process, also of another device.

| Setting | Default | Container |
| --- | --- | --- |
| `APPIUM_MEMORY_LIMIT` | `1g` | appium: Appium, the drivers and the recording of the video |
| `STF_MEMORY_LIMIT` | `1g` | stf: the STF provider of the device (a few hundred MB) |
| `CONNECTOR_MEMORY_LIMIT` | `512m` | connector: adb (Android), usbmuxd, go-ios and the tunnel (iOS, about 100 MB) |
| `UPLOADER_MEMORY_LIMIT` | `512m` | uploader: the upload of the recordings to S3 |

The values are the ones of `docker run --memory` (e.g. `768m`, `2g`); set another one in `config/settings.yml`. A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart`: a container keeps the limit it was created with. `docker stats` shows the use and the limit of every container.

### Container variables

The images of the containers of a device take many more variables than the settings above pass. A map per image in `config/settings.yml` sets them for the whole farm, `env` of a device in `config/devices.yml` for one device; the names are the ones of the README of the image, so a variable has one name in the settings, in the env file of the container and in the README of its image. `config/settings.yml.original` documents every variable an operator may need, grouped, with its default and a link to its image (uncomment a map and its lines), the device examples (`config/devices.yml.original`, `config/mac-devices.yml.original`) the `env` of a device.

| Map of `config/settings.yml` | Key of `env` of a device | Container | Image and its variables |
| --- | --- | --- | --- |
| `APPIUM_ENV` | `appium` | appium | [appium](https://github.com/zebrunner/appium#configuration): the recording (`RECORDING_CARD`, `RECORDING_TIMESTAMP`, `FFMPEG_OPTS`, the watchdog), the logs (`LOG_LEVEL`, `LOGGER_LEVEL`), the cache of the applications, Playwright, the debug |
| `UPLOADER_ENV` | `uploader` | uploader (with S3) | [artifacts-uploader](https://github.com/zebrunner/artifacts-uploader#environment): `FINISH_TIMEOUT` |
| `STF_ENV` | `stf` | stf | [mcloud-device](https://github.com/zebrunner/mcloud-device#configuration): the cleanup (`STF_PROVIDER_CLEANUP_RESET`, the keep lists), the screen, the timeouts, the wait for the services of STF, the logs |
| `IOS_CONNECTOR_ENV` | `connector` of an iOS device | connector | [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector#configuration): the automatic [reboot](#reboot-of-an-ios-device), WebDriverAgent, the logs |
| `ANDROID_CONNECTOR_ENV` | `connector` of an Android device | connector | [mcloud-android-connector](https://github.com/zebrunner/mcloud-android-connector#configuration): the automatic [reboot](#reboot-of-an-android-device), the polling, the logs |

```yaml
# config/settings.yml
APPIUM_ENV:
  LOG_LEVEL: "debug"
  RECORDING_TIMESTAMP: "false"
IOS_CONNECTOR_ENV:
  REBOOT_INTERVAL: "43200"
STF_ENV:
  STF_PROVIDER_GROUP_TIMEOUT: "7200"

# config/devices.yml
devices:
  - id: 00008110-000A1B2C3D4E0001
    name: iPhone_15
    os: ios
    env:
      connector:
        WDA_WAIT_TIMEOUT: "60"
      appium:
        # the default of the image for this device
        LOG_LEVEL:
```

- The values of a variable, from the first to the last one that applies: the default of the image, the default of the agent (`<map>_DEFAULTS` of `roles/common/defaults/main.yml`), the map of `config/settings.yml`, `env` of the device. A map of `config/settings.yml` is merged over the defaults of the agent, not instead of them: the farms record the videos with the card of the session and the time stamps of the frames (`APPIUM_ENV_DEFAULTS`: `RECORDING_CARD` and `RECORDING_TIMESTAMP` `"true"`, see [zebrunner/appium](https://github.com/zebrunner/appium#video-recording-and-artifacts)), `RECORDING_CARD: "false"` in `APPIUM_ENV` turns one off and keeps the other. Set the maps of `config/settings.yml`, not the `*_DEFAULTS` ones: a line of `config/settings.yml` replaces a whole map of the defaults.
- A value is text: a string, a number or `true`/`false` (written `true` and `false`), one line; quote it in YAML (`"true"`, `"600"`). A name without a value (`LOG_LEVEL:`) drops the variable (also a default of the agent, or a variable of the farm for one device): the default of the image applies; `""` passes an empty value. The names are `A-Z`, `0-9` and `_`, the first one a letter.
- The variables the agent sets itself (the names and the ports of the device, the tokens, the addresses of MCloud and of the grid, TLS, S3, WebDriverAgent, the wiring of the containers of a device, the paths and the ports inside the images) and the ones of the settings above (e.g. `RELAXED_SECURITY` of appium is `APPIUM_RELAXED_SECURITY`, `STF_PROVIDER_CLEANUP` of stf is `STF_PROVIDER_CLEANUP`) are refused: the deploy (`--tags validate` too) and `./zebrunner.sh doctor` name the variable and the setting that owns it. `python3 roles/common/files/container_env.py owned` lists them. The connector takes `WDA_WAIT_TIMEOUT` (`zebrunner-farm` sets the one of stf).
- `./zebrunner.sh ansible` writes the env files into `/usr/local/etc/zebrunner-farm/`: one per image (`appium.env`, `uploader.env`, `stf.env`, `ios-connector.env`, `android-connector.env`) and one per container of a device with an `env` of its own, named as the container (`device-<name>-<udid>-<container>.env`, the farm variables with the ones of the device over them); the ones of the devices of an earlier deploy are removed. The other files of the folder (`metrics.env` of the [metrics](#metrics)) are not variables of the containers: the deploy keeps them and doctor does not read them. They are readable as the settings of `zebrunner-farm` (root and the user of the deploy). `zebrunner-farm` passes the file of a container to `docker run --env-file` after its own `-e` options; docker gives `-e` the precedence over `--env-file` anyway, and takes a value of the file as it is (no quotes, no expansion).
- A change applies to the containers created after it: `./zebrunner.sh ansible`, then `zebrunner-farm restart --rolling` (device by device). `zebrunner-farm restart --dry-run` (and `start --dry-run`) shows the env file of every container it would create and its variables with their source: `default` (the agent), `farm` (`config/settings.yml`) or `device` (`config/devices.yml`). `./zebrunner.sh doctor` lists them, refuses a variable of the agent and warns when the deployed env files are not the ones of the settings.
- `zebrunner-farm stop` and `restart` wait for the uploader `FINISH_TIMEOUT` of its env file plus 10 seconds (130 by default).

### Appium security

The Appium port of a device (`appium_port`) is published on the host for mcloud-grid. Appium of the device answers only the requests of the grid, which carry the token of this host, and the ones of its own container: the others get `401` (also Appium Inspector and the WebSockets of the sessions, e.g. the logcat broadcast; use the grid, `/mcloud/wd/hub` of mcloud).

`APPIUM_RELAXED_SECURITY` of `roles/common/defaults/main.yml` is `false`: a session does not get the blanket insecure features of Appium. In particular `get_server_logs` is off, so one session cannot read the Appium log of the earlier sessions of the device (another user's capabilities and inputs). The features the tests usually need are enabled granularly instead: `APPIUM_ADB_SHELL` (`true` by default) for `mobile: shell` (adb shell of the device) and `APPIUM_CHROMEDRIVER_AUTODOWNLOAD` (`true` by default) for the automatic download of the matching chromedriver of the web and hybrid tests. Set `APPIUM_RELAXED_SECURITY: true` in `config/settings.yml` only for a feature not covered by those (the emulator console, the screen streaming, `get_server_logs`).

### Cleanup

When a device is released (the end of a test session, a user of STF leaves it), the STF container of the device uninstalls the apps installed since the container started, so the next user does not get the apps, logins and files of the previous one ([mcloud-device](https://github.com/zebrunner/mcloud-device), Android and iOS). The apps the device had at the start stay, WebDriverAgent stays, and so do the helpers of the farm installed later (the UiAutomator2 server and the settings of Appium, the agent and the apps of the MDM). The accounts of the device (e.g. Google) and the data of the apps that stay are not reset. A cleanup stops uninstalling once the device is used again.

| Setting of `config/settings.yml` | Default | Description |
| --- | --- | --- |
| `STF_PROVIDER_CLEANUP` | empty | empty: the default of mcloud-device (on); `false`: the apps stay from use to use (e.g. a host whose tests expect an app installed once); `true` |
| `CLEANUP_KEEP_PACKAGES` | empty | more apps the cleanup keeps on this host: Android packages or iOS bundle ids, or prefixes ending with `*`, separated by commas, e.g. `com.example.preinstalled,com.example.tools.*` |

A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart`. The apps of the start are the ones the device has when its container starts: install an app that must stay before `zebrunner-farm restart`, or list it in `CLEANUP_KEEP_PACKAGES`.

### Port forwarding

The port forwarding of STF (a port of the device to a host and a port the user gives, Android) connects from this host. It reaches public addresses only: a private, loopback, link-local or metadata address (also the ones a host name resolves to) is refused, so a user cannot reach the services, the docker networks or the LAN of this host through a device.

| Setting of `config/settings.yml` | Default | Description |
| --- | --- | --- |
| `STF_FORWARD_ALLOW` | empty | the networks the forwards may reach besides the public addresses, CIDRs or addresses separated by commas, e.g. the LAN of the users `192.168.10.0/24` |

A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart`.

### Remote debug

The remote debug of STF (`adb connect`, the Remote debug of the dashboard of an Android device) takes the connections from the addresses of the user who holds the device only (the browser and the API client of that user, as `stf-proxy` of MCloud sees them) and encrypts them with TLS (adb of platform-tools 30.0.0 or later upgrades the connection by itself, no `adb pair`), see [Remote debug of STF](https://github.com/zebrunner/stf/blob/develop/ZEBRUNNER.md#remote-debug). The dashboard shows the addresses a device takes and a refused connection.

| Setting of `config/settings.yml` | Default | Description |
| --- | --- | --- |
| `STF_CONNECT_TLS` | empty (`true`) | `false`: the plain adb protocol, for an adb older than platform-tools 30.0.0 |
| `STF_CONNECT_ALLOWLIST` | empty (`true`; `false` on macOS without `STF_CONNECT_ALLOW`) | `false`: any address (the adb keys of the user and TLS stay) |
| `STF_CONNECT_ALLOW` | empty | the networks the remote debug always takes besides the addresses of the user, CIDRs or addresses separated by commas, e.g. the LAN of the users when MCloud sees them through a NAT `192.168.10.0/24` |
| `STF_CONNECT_PROXY_FROM` | empty (`WG_SERVER_ADDRESS` with the [WireGuard tunnel](#wireguard-tunnel), and the gateway of the docker network of the device when MCloud is on this machine) | the address of the MCloud server as this host sees it, for the adb relay of mcloud ([Device hosts in a private network](#device-hosts-in-a-private-network)): the relay sends the address of the user in a PROXY protocol header, taken from this address only; a connection from it without the header is refused, as a header from any other address. When `WG_SERVER_ADDRESS` is an address of this host (MCloud on this machine, see [Devices on the MCloud server](#devices-on-the-mcloud-server)) the relay connects to the port of the device published on this machine and the device sees the gateway of its docker network (docker translates the address), so `zebrunner-farm` adds that gateway; the gateway is also the address of the other connections of this machine to the published ports |

The address is the one the device container sees. On macOS Docker Desktop shows its own address (`192.168.65.1` by default) for every connection, so the allowlist is off there by default (`STF_CONNECT_ALLOWLIST` empty and `STF_CONNECT_ALLOW` empty: `false` is passed; `./zebrunner.sh doctor` warns); `STF_CONNECT_ALLOW` with that address keeps it on, any client then passes it there. The tests with `zebrunner:enableAdb` connect from the host of the test, which mcloud-grid gives STF with its remoteConnect (zebrunner/mcloud-grid#287). When STF refuses a connection, the log of the device container (`docker logs device-<name>-<udid>-stf`) names the address it saw, and the address of the relay when the relay sent a header this host does not take. A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart`.

### Recordings

With S3 (`S3_BUCKET` and the other `S3_*` settings of `config/settings.yml`) appium records the video of every session and the uploader container of the device uploads it with the logs of the session to `s3://<S3_BUCKET>[/<S3_TENANT>]/artifacts/test-sessions/<session id>/`. On the farms a video starts with the card of the session and its frames have their time stamps (`RECORDING_CARD`, `RECORDING_TIMESTAMP`, see [Container variables](#container-variables)). Without `S3_BUCKET` appium records no video (`RECORD_ARTIFACTS=false`) and the device has no uploader: there is nothing to upload to, the videos filled the disk. Appium still keeps the log of every session in a folder of the volume of the logs of the device, the volume is removed with the containers (`zebrunner-farm restart`, `down`, a disconnection of a USB device). A change of S3 needs `./zebrunner.sh ansible` and `zebrunner-farm restart`.

#### S3 credentials of a host

`S3_ACCESS_KEY_ID` and `S3_SECRET` are in the environment of every uploader container of the host, so give every device host its own credentials that can only write the recordings, never the keys of an administrator or one key for the whole farm. The uploader only uploads (`aws s3 cp` of a folder: `PutObject` and the multipart upload); it never reads, lists or deletes objects. A host whose credentials leak then can't read or delete the recordings of the other hosts, and its key is revoked alone. The prefix of a host is `<S3_TENANT>/artifacts/test-sessions/` (`artifacts/test-sessions/` without `S3_TENANT`); `S3_TENANT` is a setting of the host, so a host can get a prefix of its own (e.g. `S3_TENANT: <tenant>/<host label>`) when the application that reads the recordings reads that prefix, otherwise the hosts share the prefix of the tenant and their credentials stay write-only.

An AWS IAM user per host (e.g. `mcloud-node-<host label>`, its access key in `config/settings.yml` of that host) with this policy, `<S3_BUCKET>` and `<prefix of the host>` replaced; the optional condition limits the key to the public address of the host:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "UploadTheRecordingsOfThisHostOnly",
      "Effect": "Allow",
      "Action": ["s3:PutObject", "s3:AbortMultipartUpload"],
      "Resource": "arn:aws:s3:::<S3_BUCKET>/<prefix of the host>/artifacts/test-sessions/*",
      "Condition": {"IpAddress": {"aws:SourceIp": "<public IP of the host>/32"}}
    }
  ]
}
```

MinIO takes the same policy for a user per host (`mc admin policy create`, `mc admin user add`, `mc admin policy attach`). Enable the versioning of the bucket to keep an object a leaked key overwrites. The uploader runs as the owner of the logs volume (`androidusr` of appium), not as root, and reads its markers as data (the artifacts-uploader release after 3.6.2, [artifacts-uploader#76](https://github.com/zebrunner/artifacts-uploader/pull/76)).

### Devices management

`zebrunner-farm <command> [devices...] [options]` manages the containers of the devices: `status`, `start` (creates the missing containers, starts the stopped ones, keeps the running ones), `stop`, `restart` (removes and creates them again) and `down` (removes them); `logs`, `shell` and `exec` help to debug a device; `./zebrunner.sh mdm` is the [MDM](#mdm) of a device. `zebrunner-farm help` lists the commands, `zebrunner-farm help <command>` (or `<command> --help`) shows the options and examples of one; an unknown command suggests the closest ones and exits with `2`.

- `restart` of several devices has two strategies: `--batch` (the default, `--strategy batch`) removes the containers of all the devices one by one, then creates and starts them; `--rolling` (`--strategy rolling`) removes and creates the containers device by device, the other devices keep working meanwhile. The question of a terminal shows the strategy, `s` switches it.
- `restart --rolling --when-free [--timeout <minutes>]` restarts a device only when nobody uses it, so a scheduled restart breaks no session. A device is busy while it has an owner in STF (a user took it in the dashboard, or the grid took it for a session: the last `Now owned by` / `No longer owned by` line of the log of its STF container since its start) or its Appium has an active session (`GET /wd/hub/appium/sessions` in the appium container); a device whose STF or appium does not run, or whose Appium does not answer, is free. The free devices are restarted at once, device by device, then the busy ones are checked every 30 seconds (`MCLOUD_WHEN_FREE_POLL`) and each one is restarted once it is free. After `--timeout` minutes (60 by default, `0`: no wait) a device still busy is not restarted: the summary lists it with the reason (`WiFi: not restarted, busy: owner user@example.com`, `busy: Appium session <id>`), the command to retry it, and the status is `3` (`1` when a device failed). `--when-free` is rolling by itself and refuses `--batch`. `--dry-run --when-free` shows which devices are busy now (it reads the logs of STF and asks Appium, it changes nothing). A busy device stays available to new sessions while the restart waits: on a farm busy around the clock a device whose sessions follow each other may stay busy until the timeout; a session that starts between the check and the restart of the device is broken. A nightly restart in the crontab of the user of the deploy (`crontab -e`), its summary in the log:

  ```bash
  35 0 * * * /usr/local/bin/zebrunner-farm restart --rolling --when-free --timeout 60 --quiet >> $HOME/zebrunner-daily-restart.log 2>&1
  ```

- The devices are udids or names, groups (`ios`, `android`, `usb`, `wireless`, `android-sim`, `ios-sim`, `proxy`) or patterns of the udids, names and locations in quotes (`'Samsung_*'`), several ones separated by spaces or commas; all the devices without them. A udid or a name of no device suggests the closest names, udids and groups.
- `-x` (`-e`, `--exclude`, also `-x=<devices>`) skips devices, groups or patterns, e.g. `zebrunner-farm restart android -x Pixel_8_Pro -x 'Samsung_Galaxy_S2?'`.
- `--dry-run` (`start`, `stop`, `restart`, `down`) shows what the command would do for every device and container (`would create`, `would start`, `would stop`, `would remove`; under a container it would create its env file and [variables](#container-variables) with their source) from the states of `docker ps -a`: no container, volume, network or launch agent is changed, no lock is taken, nothing is asked; the status is `0`.
- In a terminal `start`, `stop`, `restart` and `down` of a group show the numbered devices with the state of their containers and ask: Enter or `y` runs the command, `n` cancels, `f <devices>` keeps only these devices of the list, `x <devices>` excludes them, `p` picks them with [fzf](https://github.com/junegunn/fzf) (`TAB` marks several; shown when fzf is installed); `<devices>` are the numbers of the list, udids, names, groups or patterns. `-q` (`--quiet`) runs at once; a single device named exactly, udev, launchd and scripts without a terminal are not asked.
- `--pick` (`status`, `start`, `stop`, `restart`, `down`) opens fzf at once with the devices of the selection (all of them without one): `TAB` marks several, Enter picks them, Esc cancels the command; the question follows as without `--pick`. It needs fzf and a terminal: without them (or with `--quiet`, `--json`) the command fails and runs for no device. `logs`, `shell` and `exec` take `--pick` in the place of the device (`zebrunner-farm exec --pick connector adb devices`); `logs` and `shell` without a device pick it with fzf at a terminal.
- On macOS a group of the iOS devices (all the devices or `ios`) unloads the devices listener for `stop`, `down` and `restart` and loads it after `start` and `restart`; once a USB iOS device (the ones of the listener) is dropped from the group, with `-x` or at the question (`f`, `x`, `p`) or with `--pick`, the listener stays as it is: it keeps working for that device (e.g. `zebrunner-farm stop -x iPhone_15` keeps `iPhone_15` handled on a reconnect).
- Every device has a title (its name, platform, connection and udid; the counter `2/7` in a group) and one line per container: the action and the full name of the container, `running` (kept), `started`, `created <id>`, `stopped`, `removed`, `no container` or `NOT created <container>: <the error of docker>` with the fix under it; the containers after a failed one are not created. A group starts with its title and ends with a summary: the devices that succeeded, were skipped (a USB device of Linux that is not plugged in) and failed, the time, the failed devices and the command to retry them. At a terminal a spinner shows the container docker works on (not with `-q`); without a terminal (udev, systemd, launchd, a pipe) the output is plain text without colors, a line per container: `journalctl -u 'mcloud-device-*' | grep 'NOT created'`.
- The status of `start`, `stop`, `restart` and `down` is `0` when every device succeeded (a skipped one too), `3` when `restart --when-free` left a busy device (not restarted) and none failed, `1` when a device failed (a container not created, started, stopped or removed; the lock of the device not taken; an invalid device): the unit of udev of the device is failed then (`systemctl --failed`), the others go on. `2` is a wrong use (an unknown command, role or option of `logs`, `shell`, `exec`, `completion`).
- `status` of a group is a table, a row per device: the mark of each container (`C S A U`: connector, STF, appium, uploader), the uptime of appium (or of its oldest running container) and the restarts with the containers that have them, or the first container that exited; a USB device that is not plugged in is `disconnected`. The marks are green (running), amber (starting, unhealthy, restarting), red (exited, dead) and muted (no container) dots at a terminal with colors, the letters `R`, `S`, `X` and `-` without colors. `status <device>` (or `-v` for every device of a group) shows its containers: state, health, uptime and the full name, a warning with `docker logs --tail 50 <container>` for a container that restarted or is unhealthy, a failure for one that exited. The last line is the last run of the [devices watchdog](#devices-watchdog) when it ran on the host. `--watch [seconds]` shows it again every 5 seconds (or the seconds) at a terminal until Ctrl-C. The status of `status` is `0` (`1` for an invalid device).
- `status --json` prints the devices and their containers as a JSON array for the monitoring, the messages go to stderr: per device `id`, `name`, `os`, `connection`, `location`, `plugged_in` (a USB device: `true` or `false`, `null` of the other connections) and `containers` (`connector`, `stf`, `appium`, `uploader`): `exists`, and of an existing one `status` (docker: `running`, `exited`, ...), `health` (`healthy`, `unhealthy`, `starting`, `null` without a health check), `started_at`, `uptime_seconds` (of a running one) and `restarts`, e.g. `zebrunner-farm status --json android | jq -r '.[] | select(.containers.stf.health != "healthy") | .name'`.
- `doctor` is `./zebrunner.sh doctor` of the agent folder from any folder (see [Doctor](#doctor)); `doctor usb-stats [devices] [--days <n>] [--threshold <n>] [--json]` (Linux) the stability of the USB ports and whether the port or the device is to blame, see [USB stability](#usb-stability); `doctor usb-map [devices] [--days <n>] [--json]` (Linux) which device is in which port of which hub and the free ports, see [USB map](#usb-map).
- `logs <device> [role] [-f|--follow] [--tail <n>]` is `docker logs` of a container of one device (its name or udid; the last 200 lines by default), `shell <device> [role]` a shell in it (bash, or sh without it), `exec <device> <role> <command...>` runs a command in it (`docker exec -it` when both its input and its output are a terminal, else `docker exec -i`: a redirected or piped output stays byte for byte, e.g. `adb exec-out screencap -p > shot.png`); the roles are `connector`, `stf`, `appium` (the default of `logs` and `shell`) and `uploader`, e.g. `zebrunner-farm logs Pixel_7 stf -f`, `zebrunner-farm exec Pixel_7 connector adb devices`.
- The completion of the commands, the options, the devices, the groups and the roles in bash and zsh: `eval "$(zebrunner-farm completion bash)"` in `~/.bashrc` (`zsh` and `~/.zshrc` for zsh); it is `patch/completion.sh` of the agent, which asks `zebrunner-farm __complete` for the candidates: it reads the devices list only, runs no docker and changes nothing.
- `stop`, `restart` and `down` stop the containers of a device one by one and wait for them: appium first (up to 40 s: it finishes the recordings of the active sessions), then the uploader (up to 130 s: it uploads them, its `FINISH_TIMEOUT` is 120 s), STF (30 s) and the connector (10 s); `restart` and `down` remove a container after its stop and the volume of the logs after all of them. The stop of a device with the recordings to upload takes a few minutes, the macOS devices listener waits for its actions up to 30 minutes as the units of udev of Linux. They mark the device as stopped on purpose first, so the [devices watchdog](#devices-watchdog) does not start it; `start` removes the mark.

### USB stability

A device that loses its USB connection again and again (a worn cable, a worn port of a hub, a broken connector of the device) looks like many other failures: its containers come and go, STF and the battery level are stale, the sessions break. `zebrunner-farm doctor usb-stats [devices] [--days <n>] [--threshold <n>] [--json]` (Linux) reads the kernel log (`journalctl -k`, all the boots of the period of a persistent journal) and the docker log and reports every port with a disconnection:

```text
USB stability, 7 days (2026-11-11 .. 2026-11-18), threshold 10 disconnects/day

PORT         DEVICE                                 DISC  MAX/DAY  ERRORS  NOT_A_NODE  VERDICT
1-6.4.2      iPhone_15_Pro_Max (R2_A1)               517      188       3         214  port: different devices flapped here: Samsung_Note_10 (R2_A2), iPhone_15_Pro_Max (R2_A1)
1-13.4.2     Samsung_Note_10 (R2_A2)                   1        1       0           0  ok

Ports held by more than one device in the period:
1-6.4.2      Samsung_Note_10 (R2_A2) until 2026-11-07, iPhone_15_Pro_Max (R2_A1) since 2026-11-07
1-13.4.2     iPhone_15_Pro_Max (R2_A1) until 2026-11-07, Samsung_Note_10 (R2_A2) since 2026-11-07
```

- `DISC` the disconnections of the port, `MAX/DAY` the most of a day, `ERRORS` the errors of the USB protocol (`-71`, `-110`, `-32`, `-62`), `NOT_A_NODE` the failed starts of the containers of its device (`not a device node` of the docker log: the device was gone again); the device is the last one of the port (by its serial: the adb serial of Android, the UDID of iOS without its dash), an unknown device is one that is not in the devices list.
- A port flaps when it has more than `--threshold` (10) disconnections on a day: a reboot of a device, the switch of the USB mode of an iPhone or a plug by hand are 1-2 a day. The verdict of a flapping port: `port` when different devices flapped on it or its device is stable on another port (replace the cable or use another port), `device` when the device flaps on other ports too or another device was stable on the port (check the connector and the cable of the device), `unknown` for one device on one port all the period (swap it with a stable device of another port, then run it again).
- `[devices]` (names, udids, groups, patterns, `-x`): the ports these devices were on; all the ports with a disconnection without them. `--days` is the period (7 by default), `--json` the report for the monitoring (per port the days, the devices it held, the verdict). The status is `1` with a flapping port, `2` when the logs are not readable: the groups `adm` or `systemd-journal` read them (or `sudo`).
- A volatile journal has the current boot only: the report says when the kernel log starts. `./zebrunner.sh doctor` warns about the flapping ports of the last 7 days (see [Doctor](#doctor)).

### USB map

When devices or cables are swapped at the site, the first question is which device is in which port of which hub and which ports are free. `zebrunner-farm doctor usb-map [devices] [--days <n>] [--json]` (Linux) shows the USB tree of the host from sysfs (no journal needed, the state of now):

```text
build-01: 1 hubs (+1 built in), 5 of 10 ports used, 0 farm devices not on USB

1-13, 4 ports, built in, 05e3:0608, 0000:00:14.0 Intel Corporation Raptor Lake USB 3.2 Gen 2x2 (20 Gb/s) XHCI Host Controller (rev 11)
   1 1-13.1             -- empty --
   ...

3-2 (USB3 4-2), 10 ports, 2109:2813+2109:2813+2109:2813, 0000:02:00.0 Renesas Technology Corp. uPD720201 USB 3.0 Host Controller (rev 03)
   1 3-2.1              -- empty --
   2 3-2.2        480M  iPhone_15 (R1_E1)                        00008120-0010A1B2C3D4E5F6
   3 3-2.3.1            -- empty --
   ...
   7 3-2.4.1      480M  Samsung_Galaxy_S24 (R1_A1)               R3CX00000AA

Host ports, 0000:00:14.0 Intel Corporation Raptor Lake USB 3.2 Gen 2x2 (20 Gb/s) XHCI Host Controller (rev 11)
     1-8          480M  iPhone_15_Pro                            00008120-0010B2C3D4E5F6A7
     1-12         12M   unknown MYSTIC LIGHT                     A0000000001

Free ports: 3-2.1 3-2.3.1 3-2.3.2 3-2.3.3 3-2.3.4
Not on USB: Samsung_Galaxy_S22 R5CW000000B (last seen 2026-11-25 05:03:19 on 1-7.3)
```

- Every physical hub with its ports, the whole tree: a hub behind a hub is a hub of its own (`on port 2 of 1-11`). A multi-port hub is several hub chips inside: a hub chip on the last ports of another one (`43f2:1211` -> `43f2:1211` -> `0bda:5411` of a common 10-port hub, the ports `x.1 x.2 x.3 x.4.1 x.4.2 x.4.3 x.4.4.1 .. x.4.4.4`) is shown as one hub with the ports 1-10, its chips in its title; a hub that the kernel tells removable, or a USB2 hub on a USB3 hub, is a hub plugged in. The USB3 half of a hub (the `peer` of its ports in sysfs) is a part of the hub, a USB3 device is on the port of the hub with its USB3 path.
- Per hub its controller (the PCI address and the name of `lspci`: the chipset or a PCIe card) and whether it is built in (a hub of the board, its ports are not counted as free). Per port its number on the hub, its path, the speed and the device of the farm (its name, location and id, by the serial: the adb serial of Android, the UDID of iOS without its dash), an unknown USB device or `-- empty --`. The devices on the ports of the board are the host ports.
- At the end the free ports and the USB devices of the farm (`connection: usb`) that are not on USB (unplugged, a dead battery, a cable without data lines), with the port and the time the kernel log (all of it) last saw them.
- `[devices]` (names, udids, groups, patterns, `-x`): the hubs of these devices only. `--days <n>` adds the disconnects of every port in the days (`disc7d=250`, the kernel log as `usb-stats`), so a flapping port stands out; `--json` is the tree for the monitoring. The status is `1` when a device of the farm (of the devices) is not on USB, `2` without sysfs. `./zebrunner.sh doctor` warns about the devices of the farm that are not on USB.
- The order of the ports of a hub is the one of the kernel, not always the one of its case: label the ports of a hub once by plugging one device into each of them while `journalctl -k -f` (or `zebrunner-farm doctor usb-map` again) shows its path.

### Metrics

The Prometheus metrics of the devices of the host are an option, off by default: set `METRICS_ENABLED: true` and `METRICS_TOKEN` (at least 32 letters, digits and `._~+/=-`, e.g. `openssl rand -hex 24`) in `config/settings.yml`, then `./zebrunner.sh ansible`. The deploy runs `patch/metrics.py` (Python 3.8+, its standard library only) on `METRICS_ADDRESS:METRICS_PORT` (`0.0.0.0:9466` by default: set the address of the host the scrapes come to) and answers `GET /metrics` with the token as `Bearer` only (`401` otherwise); `METRICS_ENABLED: false` stops and removes it at the next deploy, so nothing runs for the metrics.

- Linux: the service `mcloud-metrics.service` (`/etc/systemd/system`, enabled), a user of its own with the groups `docker` and `systemd-journal` only, a read-only system, at most 128 MB and 20 % of a core; the token in `/usr/local/etc/zebrunner-farm/metrics.env` (root, `600`). Its log: `journalctl -u mcloud-metrics`.
- macOS: the launch agent `~/Library/LaunchAgents/ZebrunnerMetrics.plist` of the user (`600`: the token is in it), started again when it fails. Its log: `logs/metrics.log` of the agent folder. No cgroups and no kernel log: the metrics of the CPU, the memory and the USB disconnections are of Linux only.
- Between the scrapes it only waits for the events of docker (the exits and the OOM kills of the containers of the devices) and, on Linux, for the lines of the kernel log (the USB disconnections). A scrape reads `mcloud-devices.txt`, one list of the containers of the devices from docker, the cgroups of the running ones and the device nodes of udev (Linux) or `ioreg` (macOS): some milliseconds, a few MB of memory.
- The counters of the events start at `0` with the exporter (`mcloud_node_exporter_start_time_seconds`), every one of every device from its first scrape on: the `increase()` of Prometheus counts the first event too.

| Metric | Labels | What |
| --- | --- | --- |
| `mcloud_device_info` | `udid`, `device`, `platform`, `connection` | `1` for every device of `config/devices.yml` |
| `mcloud_device_usb_present` | `udid`, `device`, `platform` | `1` while a USB device is plugged in: the device node of udev (Linux), `ioreg` (macOS) |
| `mcloud_device_usb_disconnects_total` | `udid`, `device`, `platform` | Linux: the USB disconnections of the device in the kernel log, the flaps a scrape does not see too (see [USB stability](#usb-stability)) |
| `mcloud_device_container_state` | `udid`, `device`, `platform`, `role`, `state` | `1` for every container of a device (`role`: `connector`, `stf`, `appium`, `uploader`) with its state of docker: `running`, `restarting`, `exited`, `created`, ... |
| `mcloud_device_container_health` | the same and `health` | `1` with the health of a container with a healthcheck: `healthy`, `unhealthy`, `starting` |
| `mcloud_device_container_cpu_seconds_total`, `mcloud_device_container_memory_bytes` | `udid`, `device`, `platform`, `role` | Linux: the CPU time and the memory of a running container (its cgroup, see [Memory limits](#memory-limits)) |
| `mcloud_device_container_exits_total`, `mcloud_device_container_oom_kills_total` | `udid`, `device`, `platform`, `role` | The exits of a container (the restarts of docker, the stops of `zebrunner-farm`) and its OOM kills by its memory limit; every role of every device from `0` |
| `mcloud_device_container_last_exit_code` | `udid`, `device`, `platform`, `role` | The exit code of the last exit of a container |
| `mcloud_node_usb_disconnects_total`, `mcloud_node_kernel_log_up` | | Linux: the disconnections of every USB port; `1` while the kernel log is read |
| `mcloud_node_docker_up`, `mcloud_node_docker_events_up` | | `1` when docker listed the containers; `1` while its events are read |
| `process_cpu_seconds_total`, `process_resident_memory_bytes`, `mcloud_node_scrape_duration_seconds`, `mcloud_node_exporter_start_time_seconds` | | The exporter itself |

`udid`, `device` and `platform` (`ANDROID`, `IOS`) are the labels of the metrics of the grid and of STF of [MCloud](https://github.com/zebrunner/mcloud#metrics) too: a dashboard joins the sessions of a device with its containers and its USB. The host is the `instance` of the scrape:

```yaml
scrape_configs:
  - job_name: mcloud-agent
    authorization:
      credentials_file: /etc/prometheus/mcloud-agent-token
    static_configs:
      - targets: ["192.0.2.21:9466", "192.0.2.22:9466"]
```

### MDM

The MDM of the devices of MCloud ([mcloud-mdm](https://github.com/zebrunner/mcloud-mdm), `MDM_ENABLED=true` of mcloud, see [MDM of mcloud](https://github.com/zebrunner/mcloud#mdm)): the agent of mcloud-mdm as the device owner of an Android device (no factory reset), the enrollment profile of a supervised iOS device. The host reaches it with the settings of `./zebrunner.sh join` (`MCLOUD_URL`, `MCLOUD_TLS_PIN`, `MCLOUD_NODE_TOKEN`; the TLS verification of [TLS of MCloud](#tls-of-mcloud)): MCloud checks the node token and lets its own MDM in, the host needs no setting of its own for Android. The public address of the site must be in `MDM_SITE_ADDRESSES` of mcloud.

`./zebrunner.sh mdm <status|enroll|release|supervise> [devices...] [-x <devices>] [-q|--yes] [--uninstall] [--force]` prepares the devices for the farm (`zebrunner-farm` keeps the work of the running devices). The devices are selected as by `zebrunner-farm` (udids, names, groups such as `ios` or `android`, patterns in quotes, `-x` to skip some; `status` without devices: all of them), shown at a terminal before a change, then handled one by one, each with the lock of zebrunner-farm:

- `status` asks the MDM only, the device is not touched: Android `known`, `device_owner`, `last_sync_at`, `agent_version`, `managed`, `presets`; iOS `known`, `enrolled`, `last_seen_at`, `product`, `os_version`.
- `enroll` stops the containers of the device (a new device without containers is enrolled too), runs a one-shot container of the image of its connector with its USB device (Linux) or with the adb server and usbmuxd of the host (macOS), then starts the containers that ran again:
  - Android: the agent of the MDM installed, the device owner set (Android refuses it while the device has an account, e.g. Google, or a second user: remove them first), `WRITE_SECURE_SETTINGS` granted (the battery limit of Samsung and the power menu guard of the agent `6.40.4-mcloud`; an older agent has not requested it), the agent set up with the answer of the MDM (the staged form, below); the adb key of the farm (`mcloud-key-volume`), no new prompt on the device;
  - iOS: the enrollment profile of the MDM installed with the supervision identity of the farm, `MDM_SUPERVISION_P12` (a PKCS#12 file of the host) and `MDM_SUPERVISION_P12_PASSWORD` of `config/settings.yml`, without a prompt; the device must be supervised by that identity (`supervise`). A lost pairing is made again with the identity, the pairing records of the device stay in its volume `<device>-lockdown`. The [pair watchdog](#pair-watchdog) pairs a USB device that forgot the host again with the identity too (Linux).
- `supervise` (iOS) **erases** the device and prepares it without a person at the device: Activation Lock (Find My) and a passcode are checked first (the device is not erased then), the erase, the activation, the supervision with the identity of the farm (`MDM_SUPERVISION_ORG`, every Setup Assistant pane skipped: the skip keys of go-ios, from iOS 26 also the ones of Apple go-ios misses, `OSShowcase` and the `LiquidGlass` and `DeviceFeaturesTour` of iOS 27), Developer Mode (iOS 16+, none below), one restart of the device (the one of Developer Mode, else `ios reboot`: the Setup Assistant continues after a restart only), the Wi-Fi of the farm (`MDM_WIFI_SSID`, `MDM_WIFI_PASSWORD`, `MDM_WIFI_ENCRYPTION`: the MDM reaches the device over it), the enrollment; the containers of the device are created again (the device comes back on USB with another number), the connector installs WebDriverAgent again and continues the Setup Assistant: it shows "iPhone Partially Set Up" after the restart and on iOS 27 the panes no skip key hides (Liquid Glass), WebDriverAgent swipes Hello up and, while the Setup Assistant is the active app, touches the first button on the screen of `Continue`, `Not Now`, `Skip`, `Get Started`, `Continue with Partial Setup`, `Agree`, `Done`, `Set Up Later in Settings`, `Don't Use`, `Later` until `SetupDone` of the device and the home screen, then checks that an app starts (a session without an app starts in the Setup Assistant too). A device supervised already is only enrolled (`--force` erases it anyway). It asks for the word `erase` at a terminal, `--yes` without one. On Linux the one-shot container gets the USB bus of the device (the device restarts on it with another number): the other iPhones of the bus stop meanwhile (their locks are held), their containers start again at the end. About 10 minutes a device; checked with iOS 18.3 and 26.2.1 on Linux.
  - Developer Mode: the state is read from lockdown (AMFI), not from the image mounter, which a device below iOS 27 may refuse right after its supervision. A connector with `mcloud-ios devmode` (the helper of [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector)) arms the device with the request of AMFI (it restarts) and turns Developer Mode on after the restart (the request a person answers at the device otherwise); an older connector uses `ios devmode enable --enable-post-restart` of go-ios, which asks the image mounter first (the device restarts once when it refuses). When Developer Mode stays off, supervise fails: the device is supervised (and erased), but not enrolled; `./zebrunner.sh mdm supervise <device>` without `--force` continues it without an erase, also after Developer Mode is turned on at the device (Settings, Privacy & Security).
  - When WebDriverAgent cannot launch after supervise (`launchApp: could not get pid` 3 times in the log of the connector) or the apps do not start, the device restarts once (`ios reboot` in a one-shot container, the other iPhones of the bus stopped as above) and the finish runs again; then a warning tells what is left for a person: the display of the device may be off (its side button, then "Continue with Partial Setup"), or `./zebrunner.sh mdm supervise <device>` again restarts it without an erase.
- `release`: Android, the agent gives up the device owner (the restrictions of the MDM go away, no factory reset), `--uninstall` removes the agent too; iOS, the MDM removes its enrollment profile over APNs (the device leaves the MDM with every profile of it once it is online, it stays supervised).

Each call names its device (the udid, the adb serial). MCloud with `MDM_ENFORCE_NODE_BINDING=true` acts only on the devices STF binds to this node: another device is refused ("STF binds it to another node or does not know it yet"; a new device registers in STF once its containers run).

The node token, the setup of the agent and the passwords of the identity and of the Wi-Fi go to curl and to the one-shot containers on their stdin or in a folder of the process (`700`), never in the arguments of a process. On the device too, every process of the shell uid (also a process a user of the remote debug left there) reads the arguments of the others: an agent with the staged form (`features=...staged` of its status, Android 9+, mcloud-mdm with `staged=1`) gets its setup and its release on the stdin of `content write` and a call without arguments; an older agent, Android 8 or an older mcloud-mdm get the argument form with the secret, as before (`MDM_ANDROID_LEGACY_SETUP=false` of mcloud-mdm refuses it). The secret of the device (mcloud-mdm with `MDM_ANDROID_DEVICE_KEY`, its answer `staged_device=`, `command_device=`): an agent with the feature `device` (`6.40.2-mcloud`+) is set up and released with the secret of its own device instead of the shared secret of the farm, the forms of the shared secret are for older agents (while `MDM_ANDROID_SHARED_SECRET_ALLOWED` of mcloud-mdm allows them). `mdm enroll` of a device with an older agent installs the agent of the MDM over it (the device owner and the data stay) and sets it up with the secret of the device: the migration of a farm (`mdm status` shows `auth=shared` until then, `auth=device` after). A setup or release the agent refuses fails the command with its error. adb alone cannot remove the agent of a device (it is no test-only app): the test users of the remote debug cannot release a device.

### Encrypted backup

`./zebrunner.sh backup` keeps the settings of `config/` in plain text on this host (see [Settings](#settings)). With the age recipients of `BACKUP_AGE_RECIPIENTS` in `config/settings.yml` every backup also writes one encrypted archive of the secrets of this host, which only the private keys of the recipients decrypt ([age](https://age-encryption.org)): it can be copied off the host, e.g. to AWS S3. The agent uploads nothing itself and adds no schedule.

Every device host has its own clone of the agent and `./zebrunner.sh ansible` deploys the host itself (the local connection of `hosts`), the docker volumes are the ones of the host: run `./zebrunner.sh backup` on every device host, in its agent folder (`zebrunner-farm` has no backup).

| Setting of `config/settings.yml` | Default | Description |
| --- | --- | --- |
| `BACKUP_AGE_RECIPIENTS` | empty | the age recipients, separated by commas or as a YAML list: native age public keys of `age-keygen`, the post-quantum hybrid `age1pq1...` (the default of age 1.4+, `-pq` of age 1.3) or the classic X25519 `age1...`, and `ssh-ed25519 AAAA...` or `ssh-rsa AAAA...` public keys (a comment after the key is ignored); age does not mix the post-quantum recipients with the classic ones. Empty: the backup of before only. An invalid recipient: the backup of `config/` is made, the encrypted archive is not, the command exits with 1 |
| `BACKUP_KEEP` | `7` | the number of the newest encrypted archives of this host kept in the folder (with their `.sha256`), the older ones are removed after a new one; a positive integer, otherwise no archive is made and the command exits with 1 |
| `ALPINE_IMAGE`, `ALPINE_VERSION` | `alpine`, `3.24.4` | of `versions.yml`: the image of the one-shot containers of the backup: `tar` of the volumes, `age` when the host has none |

```yaml
BACKUP_AGE_RECIPIENTS:
  - age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p
  - ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPiAYO4fWdpyfldQF5VZTu68vT1SdwudUZ4ydApP8okc admin@example.com
BACKUP_KEEP: 14
```

The archive is `backup/encrypted/mcloud-agent-<host>-<time>.tar.age` (`hostname -s`, the UTC time `YYYYmmddTHHMMSSZ`) with `<name>.sha256`, the line of `sha256sum` (`sha256sum -c <name>.sha256` in the folder, `shasum -a 256 -c` on macOS); the folder is mode 700, the files 600, the folder `backup/` is out of git. It is a tar of:

| Path in the archive | What it is |
| --- | --- |
| `config/settings.yml` | the settings with the secrets of the host: the node token, the CURVE key, the WireGuard private key, the S3 keys of the recordings, the passwords of the supervision identity and of the Wi-Fi of the [MDM](#mdm) |
| `config/devices.yml` | the devices of the host |
| the file of `MDM_SUPERVISION_P12` | the supervision identity of the iOS devices: its path in the agent folder (e.g. `config/supervision.p12`) or `host/<absolute path>` for a file out of it (e.g. `host/opt/zebrunner/supervision.p12`); an unreadable one is a warning |
| `volumes/mcloud-key-volume.tar` | the adb key of the host (`/root/.android` of the Android connectors): without it every Android device asks to trust the host again |
| `volumes/device-<name>-<udid>-lockdown.tar` | the pair records of an iOS device (with the `backup/` and `wda/` folders of the connector): without them the device is paired again (the trust prompt), a wireless one over USB |

Not in the archive: what the deploy makes again from the settings (the settings of `zebrunner-farm`, the config of the [WireGuard tunnel](#wireguard-tunnel), the ssh key of the [iOS simulators](#ios-simulators) in `ssh/`), the images, the logs (the volumes `device-<name>-<udid>`), the volumes `devimages_cache` and `appium-storage-volume`, the WebDriverAgent of `WDA_FILE` (keep the build) and the code (git).

The tar is never written to disk in plain text: `patch/backup_tar.py` writes it to a pipe into age, the archive of a volume is made in memory by a one-shot container of the alpine image without network (`docker run --rm --network none -v <volume>:/data:ro`, `tar -c -C /data .`). The encrypted archive is written to the hidden file `.<name>.partial` and renamed when it is complete, removed when a step fails. age is the one of the host (`age` in `PATH`, e.g. `apt install age`, `brew install age`), otherwise the package of the alpine image in a one-shot container (`apk add age`: the host needs the alpine repository then). The volumes need docker running (Docker Desktop on macOS).

#### The keys

Make the key pair on a workstation, not on the farm, and keep the private key off the device hosts (e.g. in a password manager, and a second recipient for its loss):

```bash
age-keygen -o key.txt    # age 1.3: age-keygen -pq -o key.txt
# Public key: age1pq1...
```

The public key goes to `BACKUP_AGE_RECIPIENTS`. `age-keygen` of age 1.4+ makes a post-quantum hybrid key (`age1pq1...`, about 2000 characters; `age-keygen -pq` of age 1.3), age 1.3 and the earlier versions and `age-keygen -pq=false` of age 1.4+ a classic X25519 key (`age1...`, 62 characters); an existing ssh key works too (`ssh-ed25519 AAAA...` of `~/.ssh/id_ed25519.pub`, decrypted with `-i ~/.ssh/id_ed25519`), with classic age keys only. The age of the alpine image (1.3) knows both kinds of the keys.

#### Restore

The encrypted archive is restored by hand, `./zebrunner.sh restore` takes the folders `backup/bak_*` only. Decrypt it where the private key is, then copy the folder to the host (it has the secrets in plain text: remove it after the restore):

```bash
sha256sum -c mcloud-agent-node1-20261201T221500Z.tar.age.sha256
mkdir restore
age -d -i key.txt mcloud-agent-node1-20261201T221500Z.tar.age | tar -x -C restore
```

On the host, in the agent folder: the files to their places, the volumes into docker (stop the containers of the devices first), then the deploy:

```bash
zebrunner-farm down
mkdir -p config && cp -p restore/config/settings.yml restore/config/devices.yml config/ && chmod 600 config/settings.yml
# the supervision identity to the path of MDM_SUPERVISION_P12, e.g.: cp -p restore/config/supervision.p12 config/
for tar in restore/volumes/*.tar; do
  docker run --rm -i -v "$(basename "$tar" .tar):/data" alpine:3.24.4 tar -x -C /data < "$tar"
done
rm -rf restore
./zebrunner.sh ansible
zebrunner-farm start
```

#### Upload to S3

The agent uploads nothing; a later upload of the new archive of a host may be (`aws` of the AWS CLI v2, a schedule of your own):

```bash
./zebrunner.sh backup --yes
archive="$(ls -1 backup/encrypted/mcloud-agent-*.tar.age | sort | tail -n 1)"
aws s3 cp "$archive" "s3://<bucket>/<prefix>/"
aws s3 cp "${archive}.sha256" "s3://<bucket>/<prefix>/"
```

- The credentials of the upload are of their own (not the S3 keys of the recordings) and may only put objects into the prefix, so a stolen host can neither read nor delete the backups:

  ```json
  {
    "Version": "2012-10-17",
    "Statement": [
      {
        "Effect": "Allow",
        "Action": "s3:PutObject",
        "Resource": "arn:aws:s3:::<bucket>/<prefix>/*"
      }
    ]
  }
  ```

- The bucket: Block Public Access, versioning on (a put of the same name keeps the earlier version), Object Lock with a retention (no deletion before its end; the AWS CLI v2 sends the checksum it needs) and a lifecycle rule that expires the old archives and the noncurrent versions.

## Usage

### Android devices

- Enable the Developer Option and USB Debugging for each Android device.
- Connect an Android device physically to a USB direct port or through the hub.
- For the 1st connection, trust the device by picking "always trust..." on the device.

#### Reboot of an Android device

A device that has not been rebooted for long, with many installs and uninstalls of apps, runs out of the app UIDs of its PackageManager: no app can be installed (STF: `STFService.apk could not be installed [INSTALL_FAILED_INSUFFICIENT_STORAGE: ... could not be assigned a valid UID]` while the storage is free, its container spends its restarts) and only a reboot of the device helps. `allow_reboot: true` of the device in `config/devices.yml` (or `config/mac-devices.yml`) lets its connector reboot it (`ALLOW_REBOOT` of [mcloud-android-connector](https://github.com/zebrunner/mcloud-android-connector#reboot)), at most once per 6 hours; the same failure after its reboot is left to a person. Without it the connector log recommends the reboot. A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart <device>`.

### Wireless devices

- Android: enable Wireless debugging (or `adb tcpip 5555` over USB), set `connection: wireless` and `address` (the IP, the `id` by default).
- iOS on Linux: connect the device over USB once with `connection: usb` (it is paired with the farm), allow its lockdown over Wi-Fi: `docker exec device-<name>-<udid>-connector mcloud-ios wifi-connections <udid> on`, then set `connection: wireless` and `address` (its IP, a DHCP reservation is recommended) and re-run `./zebrunner.sh ansible devices`.
- A wireless iOS device that drops out of the Wi-Fi (asleep, rebooting, out of range) is awaited by its connector, which adds it to its netmuxd again when it is back ([mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector#wireless-netmuxd)), for `DEVICE_UNAVAILABLE_TIMEOUT` seconds (`600` of the connector by default, `0`: forever); then the connector stops and the [devices watchdog](#devices-watchdog) starts it later. `DEVICE_UNAVAILABLE_TIMEOUT` of `config/settings.yml` sets it for the iOS devices of the host (`usb` and `wireless`; for a USB device it is the time it may stay unpaired), `unavailable_timeout: <seconds>` of a device in `config/devices.yml` (or `config/mac-devices.yml`) for that device; empty keeps the default of the connector. A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart <device>`.
- iOS on macOS: pair the device with the Mac and enable "Connect via network" in Xcode, set `connection: wireless`.
- Apple TV 4K (tvOS 17+) pairs with a PIN over RemotePairing, which the containers do not support yet: start its WebDriverAgent with another tool and use `connection: proxy` with its `address`.

### iOS devices

#### Automation steps

- Enable Settings -> Developer -> Enable UI Automation.
- Settings -> Safari -> Advanced -> Web Inspector.
- Enable Siri.
- Disable screen lock:
  > Phone and Tablet: Settings -> Lock screen -> Turn display off when inactive -> select Never
  >
  > Apple TV: Settings -> General -> Sleep after -> Select never

#### Build WebDriverAgent.ipa

You need an Apple Developer account to sign in and build **WebDriverAgent**.

1. Clone **WebDriverAgent** from source you prefer. We recommend our [forked repository](https://github.com/zebrunner/WebDriverAgent) with performance improvements.

   ```bash
   git clone https://github.com/zebrunner/WebDriverAgent.git
   ```

   The fork also builds it from the command line, without the steps 2-8: `bash Scripts/zebrunner-build.sh --help` (`--sdk device` for the devices, `--sdk sim` for the simulators, signed with `--code-sign yes --team-id <team>`). The installable `.ipa` of a device build comes with [zebrunner/WebDriverAgent#17](https://github.com/zebrunner/WebDriverAgent/pull/17); an earlier device build is a `.zip` of the `.app`: put it into `Payload/` as in the steps 6-8.

2. Open **WebDriverAgent.xcodeproj** in Xcode.
3. Ensure a team is selected before building the application. To do this, go to *Targets* and select each target (one at a time). There should be a field for assigning team certificates to the target.
4. Remove your **WebDriverAgent** folder from *DerivedData* and run *Clean build folder* (just in case).
5. Build the application by selecting the *WebDriverAgentRunner* target and build for *Generic iOS Device*. Run *Product -> Build for testing*. This will create a *Products/Debug-iphoneos* in the specified project directory. *Example*: **/Users/$USER/Library/Developer/Xcode/DerivedData/WebDriverAgent-dzxbpamuepiwamhdbyvyfkbecyer/Build/Products/Debug-iphoneos**
6. Go to the "Products/Debug-iphoneos" directory and run: **mkdir Payload**
7. Copy the WebDriverAgentRunner-Runner.app to the Payload directory: **cp -r WebDriverAgentRunner-Runner.app Payload**
8. Finally, zip up the project as an *.ipa file: **zip -r WebDriverAgent.ipa ./Payload**
   > Make sure to specify relative `./Payload` to archive only Payload folder content
9. Share built ipa via WDA_FILE variable in config/settings.yml file.
   > to override WDA_FILE artifacts per each device use `wda_file` and `wda_bundleid` iOS device properties and re-execute ansible playbook.
10. The device connector installs WebDriverAgent from the ipa on Linux and on macOS (over usbmuxd of the host), a WebDriverAgent started on macOS by the host is used as is.
11. The bundle id is `com.facebook.WebDriverAgentRunner.xctrunner` (`WDA_BUNDLEID` by default): Xcode appends `.xctrunner` to the bundle id of the runner, so a build with another one (`--bundle-id <id>` of `Scripts/zebrunner-build.sh`, `PRODUCT_BUNDLE_IDENTIFIER`) needs `WDA_BUNDLEID: <id>.xctrunner` (or `wda_bundleid` of the device).
12. The iOS simulators of macOS take the unsigned simulator build (`WDA_SIMULATOR_FILE` or `wda_file` of the device, a `.app` folder or its `.zip`): `WebDriverAgentRunner-Build-Sim-arm64.zip` of the [appium/WebDriverAgent releases](https://github.com/appium/WebDriverAgent/releases) (upstream, without the changes of the fork) or `bash Scripts/zebrunner-build.sh --sdk sim` of the fork.

#### Developer Disk Images

The connector mounts the Developer Disk Image of the iOS version of the device before WebDriverAgent starts. The deploy of a host with iOS devices (`./zebrunner.sh ansible`, the `download` role) clones the images of Xcode of [zebrunner/DeveloperDiskImage](https://github.com/zebrunner/DeveloperDiskImage) (shallow and sparse: the images the connector mounts only, without the Cryptex ones; about 0.5 GB per host) and updates them on every deploy; `zebrunner-farm` mounts the folder read-only into the connectors of the iOS devices but the simulators (`/opt/zebrunner/ddi`, `DDI_DIR` of [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector#readme)). Without the folder, or without the image of the device in it, the connector downloads the image with go-ios as before (`ios image auto`, the internet).

| Setting | Default | What it is |
| --- | --- | --- |
| `DDI_ENABLED` | `true` | `false`: no clone and no mount, the connector downloads the images |
| `DDI_DOWNLOAD` | `true` | `false`: the connector does not download an image (`DDI_DOWNLOAD=false` of the connector, go-ios downloads from a third-party GitHub repository): a device without its image in `DDI_DIR` does not start, its log says `DDI_DOWNLOAD=false` |
| `DDI_REPO` | `https://github.com/zebrunner/DeveloperDiskImage.git` | the repository of the images, e.g. a mirror of the network of the host |
| `DDI_VERSION` | `main` | its branch or tag |
| `DDI_DIR` | `DeveloperDiskImages` of the agent folder (out of git) | the folder of the clone, an absolute path of its own: every deploy resets it to `DDI_VERSION` |

- A host with Android devices only clones nothing. A failed clone or update (no access to the repository) is reported (`The Developer Disk Images ... are not updated`) and does not stop the deploy: the connectors mount the earlier clone or download the images.
- A new folder is mounted into the connectors created after it: `zebrunner-farm restart ios` recreates them.
- Do not change the clone: the next deploy drops a local change of it.

#### WebDriverAgent address

WebDriverAgent has no authentication: the connector makes it listen on the loopback of the device (`USE_IP=127.0.0.1`) for the `usb` devices and on the loopback of the Mac for the simulators, the other containers of the device reach it through the connector as before, the network of the device (its Wi-Fi) does not (`WDA_BIND_ADDRESS` of [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector#webdriveragent-address), zebrunner/mcloud-ios-connector#146). The `wireless` devices are reached over the network, their WebDriverAgent listens on every interface. The MJPEG port follows it with a WebDriverAgent build that binds its MJPEG server to `USE_IP` too, an older build keeps it on every interface.

| Setting | Default | What it is |
| --- | --- | --- |
| `WDA_BIND_ADDRESS` | empty: `auto` of the connector | `all`: every interface of the device (the behaviour before), for a tool that reaches WebDriverAgent at the Wi-Fi address of the device and not through the farm; an IP address: that one |

A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart ios`.

#### WebDriverAgent log

The log of WebDriverAgent (XCTest, `wda.log` of the volume of the logs of the device) grows by 4-5 GB a day per device on a busy farm, and nobody reads it unless it is shared into the artifacts of the sessions. `SHARE_WDA_LOG` is passed to the connector ([mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector)) and to appium ([appium](https://github.com/zebrunner/appium)) of every iOS device:

| Setting | Default | What it is |
| --- | --- | --- |
| `SHARE_WDA_LOG` | `false`: no log of WebDriverAgent | `true`: the connector writes the log and appium moves it into the artifacts of every session ([Recordings](#recordings)); with `false` the connector writes none and appium empties the log an older connector still writes |

An older connector writes the log whatever the setting: with the older images the setting only controls the sharing by appium, as before. A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart ios`.

#### Reboot of an iOS device

Sometimes testmanagerd of an iPhone stops answering (often after a mass restart of the containers): WebDriverAgent hangs at `loading Accessibility`, the connector restarts until `RESTARTS_LIMIT` and only a reboot of the device helps. `allow_reboot: true` of the device in `config/devices.yml` (or `config/mac-devices.yml`; iOS with the `usb` or `wireless` connection) lets its connector reboot it (`ALLOW_REBOOT` of [mcloud-ios-connector](https://github.com/zebrunner/mcloud-ios-connector#wda-cant-start-reboot)): after 3 starts in a row with this failure, at most once per 6 hours; a device that fails again after its reboot is left to a person, and an iOS 17+ device with a passcode is rebooted only when the connector keeps a backup of its pair record. Without it the connector log recommends the reboot. A change needs `./zebrunner.sh ansible` and `zebrunner-farm restart <device>`.

### iOS simulators

The iOS and tvOS simulators of a macOS host (`connection: ios-sim`) run on the host, outside of docker. Their connector and appium containers run `xcrun simctl` (and copy the apps) on the host over ssh, through `host.docker.internal`. The apps under test of a simulator are not sandboxed from the user that runs it, so the simulators run as a dedicated user, `SIMULATOR_USER` (`mcloud-sim` by default):

- the deploy creates it: hidden (not in the login window), with a group and a home (`/Users/mcloud-sim`, mode 700) of its own, no password;
- an ACL (`chmod +a ... deny`) denies it the home and the agent folder of the user of the deploy: the settings (`config/settings.yml` with the node token, the CURVE key, the S3 keys, the supervision identity of the MDM, the WireGuard key), `~/.ssh`, the scripts of the agent. `/usr/local/etc/zebrunner-farm.env` is readable by the user of the deploy only;
- the ssh key of the simulators (`ssh/id_ed25519` of the agent folder, mounted read-only into the containers of the simulators) is authorized for that user only, in `/Users/mcloud-sim/.ssh/authorized_keys` (owned by root, so the user cannot change it), with `restrict` (no forwarding, no pty), `from="<SIMULATOR_SSH_FROM>"` (`127.0.0.1,::1`: Docker Desktop connects the containers to `host.docker.internal` from the loopback of the Mac; another address for another docker runtime) and `command="/usr/local/bin/zebrunner-simulator-ssh"`. The forced command runs the command of the container with a shell and an environment of its own: no interactive shell, no login files of the user, a fixed `PATH`, private new files (umask 077). The user is the boundary, the command runs with its rights only;
- with Remote Login for "Only these users" the deploy adds it to them (`com.apple.access_ssh`);
- the [firewall of the simulators](#firewall-of-the-simulators) refuses that user the services of the farm on the host: the apps under test share the network and the local sockets of the host;
- the deploy and `./zebrunner.sh doctor` check that `xcrun simctl` of that user knows the simulators of the devices.

A simulator is of the user that created it (`~/Library/Developer/CoreSimulator` of the user): create the simulators of the farm as `SIMULATOR_USER`, with the key of the agent, from the agent folder:

```bash
ssh -i ssh/id_ed25519 mcloud-sim@127.0.0.1 xcrun simctl list runtimes
ssh -i ssh/id_ed25519 mcloud-sim@127.0.0.1 xcrun simctl create iPhone_16 com.apple.CoreSimulator.SimDeviceType.iPhone-16 com.apple.CoreSimulator.SimRuntime.iOS-18-2
```

`create` prints the udid of the new simulator: it is the `id` of the device in `config/devices.yml`.

Migration of a macOS host of an earlier version (its simulators run as the user of the deploy, the key was authorized in `~/.ssh/authorized_keys` of that user):

1. `git pull`, then `./zebrunner.sh ansible`: the deploy creates `mcloud-sim`, authorizes the key for it and removes the key from `~/.ssh/authorized_keys` of the user of the deploy. It reports the simulators of `config/devices.yml` that `mcloud-sim` does not have: all of them, they are simulators of the user of the deploy.
2. Create the simulators again as `mcloud-sim` (above), with the same device types and runtimes (`xcrun simctl list devices` of the user of the deploy shows them), and put their new udids into `config/devices.yml`.
3. `./zebrunner.sh ansible` and `zebrunner-farm restart <the simulators>`; `./zebrunner.sh doctor` checks them.
4. The old simulators of the user of the deploy are not used any more: `xcrun simctl delete <udid>` as that user removes them.

`SIMULATOR_USER` set to the user of the deploy keeps the behaviour of the earlier versions (no user is created, the key is authorized for the user of the deploy with the same options, no firewall of the simulators): the apps under test read the secrets of the host and reach its adb server and usbmuxd, the deploy and `./zebrunner.sh doctor` warn about it.

#### Firewall of the simulators

The apps under test of a simulator are processes of `SIMULATOR_USER` on the host: they share the network of the Mac and its local sockets. The services the farm keeps on the loopback of the Mac for the containers have no authentication: the adb server of the USB Android devices (`ADB_SERVER_SOCKET_ADDRESS`, a shell on every one of them), usbmuxd (the relay of `USBMUXD_SOCKET_ADDRESS` and its socket `/var/run/usbmuxd`: the pair records and the services of the USB iOS devices), WebDriverAgent of the other simulators. So the deploy turns on a firewall for that user when the host has simulators:

- the packet filter of macOS (pf) refuses at once the TCP connections the user opens to the ports of the farm on the addresses of the Mac (the loopback and the other addresses all go through `lo0`): the ports of `USBMUXD_SOCKET_ADDRESS` and `ADB_SERVER_SOCKET_ADDRESS`, and the host ports of the devices of `config/devices.yml` (`appium_port`, `adb_port`, `min_port`-`max_port`, `connect_port`, `wda_port` and `mjpeg_port`, `wda_port` + 1 without it, the port of `address`); with the [WireGuard tunnel](#wireguard-tunnel) also TCP and UDP to `WG_NETWORK` (MCloud and the other hosts of the farm). The rules match the user (`user <uid>`) and the first packet of a connection only (`flags S/SA`): the connections Docker Desktop opens to the WebDriverAgent of a simulator (a port the user listens on) pass, the connections of the other users and the other ports of the user are not filtered (an app may run its own servers on the loopback);
- an ACL (`chmod +a "user:mcloud-sim deny read,write,append"`) denies the user the socket of usbmuxd;
- the rules are the anchor `zebrunner.simulators` (`/etc/pf.anchors/zebrunner.simulators`, rendered from the devices at every deploy), evaluated by a block of `/etc/pf.conf` between the lines `# >>> zebrunner-mcloud simulators` and `# <<< zebrunner-mcloud simulators`, before the rules of macOS. `/usr/local/bin/zebrunner-sim-firewall up <user>` loads them, adds the block to `/etc/pf.conf` when it is missing (e.g. after an upgrade of macOS; `pfctl -n` checks the new file first), turns pf on with a reference of its own (`pfctl -E`: pf stays on when another program releases its reference) and sets the ACL; the deploy runs it and the launch daemon `com.zebrunner.sim-firewall` at every boot (again after a failure, e.g. no socket of usbmuxd yet; its log: `/var/log/zebrunner-sim-firewall.log`);
- a host without simulators, or with `SIMULATOR_USER` the user of the deploy, gets no firewall: the next deploy removes an earlier one (`zebrunner-sim-firewall uninstall`: the rules, the ACL, the block of `/etc/pf.conf`, the launch daemon and the files; pf stays on while other programs hold their references), and so does `./zebrunner.sh shutdown`;
- `./zebrunner.sh doctor` warns when the firewall is not deployed or off; turn it on again with `sudo launchctl kickstart -k system/com.zebrunner.sim-firewall` or `./zebrunner.sh ansible`. `sudo pfctl -a zebrunner.simulators -s rules` shows the loaded rules.

The firewall does not limit what the apps reach elsewhere: the network of the host, the internet and the published ports of the devices from the network (published on `WG_ADDRESS` only with the WireGuard tunnel).

### SmartTestFarm

- Open in your browser `http://<PUBLIC_IP>/stf`, authenticate yourself based on preconfigured auth system.
- The connected device should be available in STF.
- Disconnect the device from the server. Device containers will be removed asap, then, in 15-30 sec, the device should change the state in STF to disconnected as well.
- Use different commands from `zebrunner-farm start/stop/restart/down/status` to manage all devices, a device by udid or name, or all devices of a platform (ios/android).
  > Run `zebrunner-farm help` to see available commands and options, see [Devices management](#devices-management).

## Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `./zebrunner.sh ansible` fails on `Pull Zebrunner images` and `Check that images failed to pull exist locally` with `denied: Your authorization token has expired` or `403 Forbidden` | an expired login to public.ecr.aws in `~/.docker/config.json` of the user who runs the deploy (it pulls as this user, not as root): the images are public, `docker logout public.ecr.aws` (or log in again) |
| Linux: `./zebrunner.sh ansible` fails on `Pull Zebrunner images` with `permission denied while trying to connect to the Docker daemon socket` | the user is not in the `docker` group: `sudo usermod -aG docker $USER`, log in again |
| the pull fails with `manifest unknown` | the tag of `versions.yml` (or of `config/settings.yml`) is not published, see the images of the current [mcloud](https://github.com/zebrunner/mcloud) |
| Linux: the deploy passed, the devices plugged in before it have no containers | udev starts them on the next connection only: `zebrunner-farm start` |
| `./zebrunner.sh join` stops with `the TLS key of the server is not the pinned one` | the join string is of another MCloud (or the address of the join string leads elsewhere), or a man in the middle; a new TLS key of MCloud needs a new join string |
| `./zebrunner.sh join` stops with `MCloud refused the enrollment (HTTP 403)` | the invite is used, expired, replaced by a newer one of the label, or of another label: a new `./zebrunner.sh node-invite` on the MCloud server |
| `zebrunner-farm start` fails with `cannot assign requested address` (Linux) or `bind ... can't assign` (macOS) | the [WireGuard tunnel](#wireguard-tunnel) is on and its interface is down: `./zebrunner.sh doctor`; once it is up `zebrunner-farm start` (Linux: `mcloud-wireguard-up` does it after `wg-quick@mcloud-node`, `journalctl -u mcloud-wireguard-up`) |
| the containers are healthy, the devices are not in STF | `./zebrunner.sh doctor`: MCloud does not know or revoked this host (a new invite and `./zebrunner.sh join`), its address in MCloud is not `STF_PROVIDER_HOST`, the devices are not bound to it (the containers created before `join`: `./zebrunner.sh ansible`, `zebrunner-farm restart`); the STF triproxies log `Refused the ZeroMQ client ... with the unknown key` for a key MCloud does not know, see [ZeroMQ security](#zeromq-security) |
| the devices are in STF, not in the grid; Appium logs `An attempt to register with the grid <hub URL> was unsuccessful` | the reason is in the log of Appium (`device-<name>-<udid>-appium`) or of `mcloud-grid`: `is not reachable from the hub` - `STF_PROVIDER_HOST` and `appium_port` are not reachable from the MCloud server (in its network the address of this host there, see [Device hosts in a private network](#device-hosts-in-a-private-network)); an unknown or revoked node token, or a node url whose host is not the address of the invite - `./zebrunner.sh doctor`, see [Grid registration](#grid-registration) |
| a free device is `Low Battery` in STF, the grid skips it | the charge is below the threshold of MCloud (`STF_PROCESSOR_LOW_BATTERY_THRESHOLD`, `15` %) and not yet up to its release level (`25` %), see [Devices skipped by automation of mcloud](https://github.com/zebrunner/mcloud#devices-skipped-by-automation); a user may still use it. A device that stays low does not charge: its cable or the port of its hub ([USB stability](#usb-stability), [USB map](#usb-map)), its battery |
| a free device is `Unhealthy` in STF, the grid skips it | it did not answer a reservation: STF sets it online again as soon as its `-stf` container answers, a container that hangs needs `zebrunner-farm restart <device>`; or appium marked it (no space left, an unfinished setup, the note of the device in STF tells it): fix the cause, then `zebrunner-farm restart <device>` |
| the screenshots or the app installs of the devices fail | MCloud refuses the token of this host (`./zebrunner.sh doctor`), or `PUBLIC_IP` is not reachable from this host (e.g. the public address of a server of the same network behind a NAT without hairpin: resolve it to its address in the network) |
| no video of the sessions, the devices have no `-uploader` container | no `S3_BUCKET` in `config/settings.yml`: appium records no video and the devices get no uploader, see [Recordings](#recordings) |
| macOS: an iOS simulator is not in STF, the log of its `-stf` container stops after `connecting to WdaMjpeg` | the amd64 mcloud-device under emulation: the arm64 one of a multi-platform mcloud-device image is needed on Apple Silicon (`docker image inspect <image> --format '{{.Architecture}}'`) |

Run `./zebrunner.sh doctor` first, see [Doctor](#doctor). Follow the below algorithm to identify any configuration issues with MCloud agent:

- macOS: the devices listener logs into `logs/listener.log` and `logs/listener.err.log`, the usbmuxd sharing (socat) into `logs/usbmuxd-socat.log` and `logs/usbmuxd-socat.err.log` of the MCloud agent directory. `listener.log` is rotated by newsyslog (10 MB, 7 bzip2 archives, `/etc/newsyslog.d/zebrunner-mcloud.conf`). Loaded agents are shown by `launchctl list | grep zebrunner`.
- Linux: enable the debug log level for udev rules: `sudo udevadm control --log-priority=debug`.
- Linux: the connections and disconnections of a USB device and the output of `zebrunner-farm` for them are in the journal of its units:

  ```bash
  journalctl -f -u 'mcloud-device-*@<id>'
  ```

- If there are no updates during connection/disconnection, please, verify the correctness of:
  - device udid values,
  - presence of `/usr/local/bin/zebrunner-farm` and of its settings `/usr/local/etc/zebrunner-farm.env`,
  - correctness of `/usr/local/bin/mcloud-devices.txt` and `/etc/udev/rules.d/90_mcloud.rules` files.
- Read carefully the `zebrunner-farm` output in syslog to identify the exact failure during containers creation.
- Analyze device container logs if the status is not `healthy`:

  ```bash
  docker ps -a | grep device
  # device connector container (adb for Android, usbmuxd and WebDriverAgent for iOS):
  docker logs -f device-<Name>-<udid>-connector
  # appium container:
  docker logs -f device-<Name>-<udid>-appium
  # STF provider container:
  docker logs -f device-<Name>-<udid>-stf
  # artifacts uploader container:
  docker logs -f device-<Name>-<udid>-uploader
  # the same by the name or the udid of the device (appium by default):
  zebrunner-farm status <Name>
  zebrunner-farm logs <Name> connector -f
  ```

- If you have any problems running ansible:
  - Make sure you have sudo access and try to run ansible with sudo permissions.
  - Try to run ansible commands manually: `agent.yml` deploys the role of the OS of the host (`devices` of Linux, `mac-devices` of macOS); `devices.yml` and `mac-devices.yml` of the earlier commands import it

  > To download the required components and register the devices:

  ```bash
  ansible-playbook -vvv --ask-become-pass -i hosts agent.yml
  ```

  > To deploy without the download of the images (the role of the OS only):

  ```bash
  ansible-playbook -vvv --ask-become-pass -i hosts agent.yml --tag registerDevices
  ```

  Ubuntu 25.10+ has sudo-rs as `sudo`: ansible does not recognize its password prompt and stops with "Timed out waiting for become success or become password prompt". `./zebrunner.sh ansible` uses `sudo.ws` (the original sudo, `sudo apt install sudo`) then, add `--extra-vars ansible_become_exe=sudo.ws` to the commands above.

  > To run it non-interactively, keep the sudo password in an ansible-vault encrypted file instead of the command line (use `--vault-password-file` instead of `--ask-vault-pass` for automation):

  ```bash
  ansible-vault create become.yml    # with the line: ansible_become_password: PSWD
  ansible-playbook -vvv -i hosts --extra-vars @become.yml --ask-vault-pass agent.yml
  ```

## Development

The `tests` folder covers zebrunner.sh, the ansible roles and templates, zebrunner-farm, the macOS devices listener and the usbmuxd_watch binary. docker, sudo, launchctl, usbmuxd and other host tools are replaced by stubs, so the tests change nothing on the host.

- Run all linters and tests on this machine, then in the Linux docker image of `tests/Dockerfile` (macOS specific tests are skipped on Linux):

  ```bash
  make check
  ```

  > The linters of `tests/requirements-lint.txt` are installed into `.venv` automatically; ansible-core needs Python 3.13+, so where `python3` is older (macOS) create `.venv` with a newer one first, e.g. `python3.13 -m venv .venv`. On macOS install hadolint with `brew install hadolint`: the hadolint-py wheel for macOS is broken.

- Run a part of the checks with `make lint`, `make test` or `make docker`, `make` lists the targets.
- `make test` (`tests/run_all.sh`) runs the test scripts in parallel, `TEST_JOBS` of them at once (the number of CPUs by default; `TEST_JOBS=1` runs them one after another with their output as it comes): the output of a script is printed whole when it ends, in the order of the names, with its time, then the failed scripts. The scripts that change the state of the whole machine (a macOS user, pf, a launch daemon, fixed ports: `tests/simulator_user_test.sh`) are listed in `serial` of `tests/run_all.sh` with their reasons: they run alone, one after another, after the others. A script also runs alone (`tests/farm_test.sh`). Every script has its own work folder, stubs and fake services, so the scripts do not depend on each other; a long test is split by its sections into scripts of a minute or two, their shared setup is in `tests/<subject>_lib.sh` (`ansible_lib.sh` of the roles, `farm_lib.sh` of zebrunner-farm, `zebrunner_lib.sh` of zebrunner.sh, `zebrunner_doctor_lib.sh` of its doctor).
- `make attest-macos` runs `make lint test` on a Mac for the pushed HEAD without a local change (`PR=<number>` or `REF=<ref>`: for that commit, in a temporary worktree) and sets its commit status `tests (macos-local)`, a tree attested before is not tested again: CI then skips the macOS runner (the runs waiting for it run again), which GitHub often does not give in time (the jobs `macos-gate` and `macos`, the verdict the release needs; README.md#the-macos-tests of mcloud-conventions). It needs `gh` logged in as an attester; the macOS steps of CI beyond `make test` (the user of the simulators, the build of `usbmuxd_watch`) are not run.
- `tests/golden/farm-linux.txt` and `tests/golden/farm-macos.txt` are the `docker` and `launchctl` calls and the output of `zebrunner-farm` for every kind of device (`tests/farm_golden_test.sh`): a change of the containers fails the test. They name the images of `versions.yml` by `<NAME_VERSION>` (`mcloud-device:<DEVICE_VERSION>`), so a new version changes none of them. After an intended change regenerate them and review their diff in the pull request:

  ```bash
  UPDATE_GOLDEN=1 tests/farm_golden_test.sh
  ```

- The roles: `devices` (Linux) and `mac-devices` (macOS) deploy the agent of the OS; `common`, their dependency (`meta/main.yml`), has the values by default and the checks of the settings and the devices shared by both (`roles/common/tasks/checks.yml`, imported after the check of the OS; the checks of the devices of both OS are `roles/common/files/devices.py`, the variables of the containers `roles/common/files/container_env.py` with the variables the agent owns, both run by the deploy with the python of ansible and by `./zebrunner.sh doctor`), and `zebrunner-farm` (`roles/common/tasks/farm.yml`): one static script of both OS (`roles/common/files/zebrunner-farm`, the branches of `FARM_OS`) with its settings rendered into an env file (`roles/common/templates/zebrunner-farm.env`); the tests run it with `ZEBRUNNER_FARM_ENV`; `download` pulls the images and clones the Developer Disk Images of the iOS devices (also with `common` as its dependency).
- With `JUNIT_DIR` set, `tests/lint.sh` and every test write JUnit XML into it. CI publishes the results as annotations and a job summary, and keeps the XML files as artifacts.
- CI runs the tests on Linux and macOS on every push and merge group; a pull request runs them on macOS only when it changes a file the macOS tests use: all but the docs, the settings of the linters, `roles/devices` and `tests/Dockerfile` (the list `.github/macos-paths`).
- A pull request is merged through the merge queue of `develop`: `gh pr merge <number>`, without `--delete-branch`; the group tests the merge with the latest `develop` once, and its push skips the tests (README.md#the-merge-queue of mcloud-conventions).
- The code that passed the tests before (a merge of a pull request up to date with `develop`, a release, a change of the documentation of `.github/tested-tree-ignore` only) skips them: `tests` passes in seconds and asks for no macOS runner when `tests (macos-latest)` passed on it (README.md#the-tested-trees of mcloud-conventions); a manual run tests everything.
- A release is a tag of git `X.Y` or `X.Y.Z` on `main` with its GitHub release, greater than the latest release (the GitHub release marked Latest); no file keeps the version, `develop` has none (CONVENTIONS.md#versions). `make release VERSION=<version>` (`tests/release.sh`, README.md#the-releases of mcloud-conventions) opens the pull request `release: <version>` into `main` of the branch `release-<version>`: `develop` with `main` merged into it and the pins of the hook `tests/release_pins.sh <version>`, `DEVICE_VERSION`, `APPIUM_VERSION`, `IOS_CONNECTOR_VERSION` and `ANDROID_CONNECTOR_VERSION` of `versions.yml` set to the latest releases of mcloud-device, appium, mcloud-ios-connector and mcloud-android-connector (the GitHub release marked Latest of each one, a tag without a GitHub release is not a release; `UPLOADER_VERSION` stays as it is). It fails, and pushes nothing, when one of them has no release or its image is not published, and when the STF of the release of mcloud-device (the `FROM` of its `Dockerfile`) is not `TAG_STF` of the latest release of [mcloud](https://github.com/zebrunner/mcloud): it tells which one to release first. So the order of a release of the farm is stf, mcloud-device (its hook pins the latest release of stf), the other images, mcloud (its hook pins the latest release of stf too), then mcloud-agent. After its CI a maintainer merges it and tags the merge commit (`git fetch origin && git tag <version> origin/main && git push origin <version>`): CI of the tag runs all the checks and creates the GitHub release. The banner of `zebrunner-farm` shows the version of the agent folder: its release (the tag of the commit), else `develop-<sha>`.
- The `usbmuxd_watch` binary of the `mac-devices` role is built from `roles/mac-devices/files/usbmuxd_watch.c` and the pinned release tarballs (sha256) of libplist, libimobiledevice-glue and libusbmuxd. After a change of the source or of a library version, rebuild it on macOS with the Xcode command line tools and commit it. CI builds it the same way in its macOS tests job and runs `tests/usbmuxd_watch_test.sh` on the result too; it does not compare the result with the committed binary, which another Xcode builds differently:

  ```bash
  scripts/build_usbmuxd_watch.sh
  ```

The conventions of the style, the formatting and the tooling of this repository are in [CONVENTIONS.md](CONVENTIONS.md), the same in all the MCloud repositories.

## Support

- [Zebrunner PRO](https://zebrunner.com)
- [Zebrunner CE](https://zebrunner.github.io/community-edition)
- [Zebrunner Reporting](https://zebrunner.com/documentation)
- [Carina Guide](http://zebrunner.github.io/carina)
- [Demo Project](https://github.com/zebrunner/carina-demo)
- [Telegram Channel](https://t.me/zebrunner)

## License

[Apache License 2.0](LICENSE)
