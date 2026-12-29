#!/usr/bin/env python3
"""The variables of the containers of the devices (README.md#container-variables), the same for the deploy and doctor.

  container_env.py check                  the maps of the settings and of the devices of stdin (JSON: {"settings":
                                          {"APPIUM_ENV": {...}, ...}, "devices": [...]}): the names and the values of
                                          their variables, none the agent owns
  container_env.py render                 the env files of stdin as JSON {"<file>": "<text>"}: one per container of the
                                          farm, one per container of a device with variables of its own
  container_env.py file <devices file> <env folder> <settings files...>
                                          doctor: the check of the YAML files (a later one replaces a whole setting of
                                          an earlier one, as the playbooks load them), then `<ok|info|warn> <message>`
                                          lines: the variables, their sources and the env files of the folder (an empty
                                          folder: not compared)
  container_env.py owned [<setting>]      the variables the agent owns, of the map of the setting (e.g. APPIUM_ENV):
                                          `<name> <owner>` lines

The values of a map are strings, numbers or true/false; an empty value (null) drops the variable, so the default of the
image applies. The deploy runs it with the python of ansible (stdin), doctor with a python with PyYAML. The checks print
the problems with exit code 1.
"""

import json
import os
import re
import sys

NAME = re.compile(r"[A-Z][A-Z0-9_]*")

# the maps of config/settings.yml: the setting, the key of env of a device, the env file of the farm; the defaults of
# the agent are <setting>_DEFAULTS (roles/common/defaults/main.yml), a map of the settings is merged over them
MAPS = [
    ("APPIUM_ENV", "appium", "appium.env"),
    ("UPLOADER_ENV", "uploader", "uploader.env"),
    ("STF_ENV", "stf", "stf.env"),
    ("IOS_CONNECTOR_ENV", "connector", "ios-connector.env"),
    ("ANDROID_CONNECTOR_ENV", "connector", "android-connector.env"),
]
CONTAINERS = ["appium", "uploader", "stf", "connector"]
# the names of the env files render() writes; the folder has others (metrics.env of roles/common/tasks/metrics.yml, a
# secret of root), which doctor does not read and the deploy keeps: the patterns of the cleanup of
# roles/common/tasks/farm.yml are these
FILES = re.compile("|".join(re.escape(file) for _, _, file in MAPS) + rf"|device-.+-({'|'.join(CONTAINERS)})\.env")
SETTINGS = "of config/settings.yml"
DEVICE = "of the device in config/devices.yml"
FARM = "zebrunner-farm: the wiring of the containers of a device"
IMAGE = "the image: a path, a port or a value of its build"
JOIN = f"./zebrunner.sh join {SETTINGS} (README.md#node-enrollment)"
TLS = f"STF_TLS_INSECURE and STF_TLS_PIN {SETTINGS} (README.md#tls-of-mcloud)"
S3 = f"the S3_* settings {SETTINGS} (README.md#recordings)"


def same(*names):
    """The variables of the settings of the same name."""
    return {name: f"{name} {SETTINGS}" for name in names}


# the variables the agent owns: zebrunner-farm sets them (tests/container_env_test.sh checks that every -e of
# zebrunner-farm is here) or they are the wiring and the paths of the images; a map that has one is refused. The value
# is the owner, or (owner, the settings of the maps it is owned in) for a variable another container takes as a setting
OWNED = {
    # the device of config/devices.yml
    "PLATFORM_NAME": f"os {DEVICE}",
    "DEVICE_UDID": f"id {DEVICE}",
    "ADB_TRANSPORT_SERIAL": f"id {DEVICE}",
    "DEVICE_NAME": f"name {DEVICE}",
    "STF_PROVIDER_DEVICE_NAME": f"name {DEVICE}",
    "DEVICE_LOCATION": f"location {DEVICE}",
    "STF_PROVIDER_NAME": f"STF_PROVIDER_NAME {SETTINGS} and location {DEVICE}",
    "DEVICE_CONNECTION": f"connection {DEVICE}",
    "DEVICE_ADDRESS": f"address {DEVICE}",
    "ANDROID_DEVICE": f"id and address {DEVICE}",
    "DEVICE_BUS": f"{FARM} (the USB device of udev)",
    "DEVICE_WDA_PORT": f"wda_port {DEVICE}",
    "DEVICE_MJPEG_PORT": f"mjpeg_port {DEVICE}",
    "APPIUM_PORT": f"appium_port {DEVICE}",
    "ADB_PORT": f"adb_port {DEVICE} (5037 of the connector)",
    "ADB_TRANSPORT_PORT": f"adb_port {DEVICE}",
    "ADB_TRANSPORT_SERVER": f"ADB_SERVER_SOCKET_ADDRESS {SETTINGS}",
    "STF_PROVIDER_MIN_PORT": f"min_port {DEVICE}",
    "STF_PROVIDER_MAX_PORT": f"max_port {DEVICE}",
    "STF_PROVIDER_CONNECT_PORT": f"connect_port {DEVICE}",
    "ALLOW_REBOOT": f"allow_reboot {DEVICE}",
    "DEVICE_UNAVAILABLE_TIMEOUT": f"DEVICE_UNAVAILABLE_TIMEOUT {SETTINGS} and unavailable_timeout {DEVICE}",
    "WDA_FILE": f"WDA_FILE (WDA_SIMULATOR_FILE) {SETTINGS} and wda_file {DEVICE}",
    "WDA_BUNDLEID": f"WDA_BUNDLEID {SETTINGS} and wda_bundleid {DEVICE}",
    # the connection to MCloud
    "STF_PROVIDER_HOST": JOIN,
    "STF_PROVIDER_PUBLIC_IP": JOIN,
    "PUBLIC_IP_PORT": JOIN,
    "PUBLIC_IP_PROTOCOL": JOIN,
    "STF_PROVIDER_CONNECT_SUB": JOIN,
    "STF_PROVIDER_CONNECT_PUSH": JOIN,
    "STF_PROVIDER_CONNECT_APP_DEALER": JOIN,
    "STF_PROVIDER_CONNECT_DEV_DEALER": JOIN,
    "STF_ZMQ_CURVE_SERVER_PUBLIC_KEY": JOIN,
    "STF_ZMQ_CURVE_SECRET_KEY": JOIN,
    "STF_NODE_TOKEN": JOIN,
    "NODE_REGISTRATION_TOKEN": JOIN,
    "SELENIUM_HOST": f"SELENIUM_HUB_HOST and GRID_TLS {SETTINGS} (README.md#grid-registration)",
    "SELENIUM_PORT": f"SELENIUM_HUB_PORT and GRID_TLS {SETTINGS} (README.md#grid-registration)",
    "SELENIUM_PROTOCOL": f"GRID_TLS {SETTINGS} (README.md#grid-registration)",
    "REMOTE_CONNECT_HOST": f"REMOTE_CONNECT_HOST {SETTINGS}",
    "STF_API_URL": f"STF_API_URL {SETTINGS}",
    "STF_AUTH_TOKEN": "none: deprecated, appium updates its device in STF with the node token of the host",
    # TLS of MCloud
    "MCLOUD_CA_PEM": TLS,
    "MCLOUD_TLS_PIN": TLS,
    "STF_TLS_INSECURE": TLS,
    "NODE_TLS_REJECT_UNAUTHORIZED": TLS,
    "NODE_EXTRA_CA_CERTS": TLS,
    # the recordings
    "RECORD_ARTIFACTS": S3,
    "S3_KEY_PATTERN": S3,
    "S3_BUCKET": S3,
    "S3_KEY": S3,
    "ENDPOINT_URL": S3,
    "AWS_ACCESS_KEY_ID": S3,
    "AWS_SECRET_ACCESS_KEY": S3,
    "AWS_SESSION_TOKEN": S3,
    "AWS_DEFAULT_REGION": S3,
    # the named settings of the agent
    **same(
        "APPIUM_APP_SIZE_DISABLE",
        "APPIUM_APP_FETCH_RETRIES",
        "APPIUM_MAX_LOCK_FILE_LIFETIME",
        "APPIUM_APP_WAITING_TIMEOUT",
        "STF_PROVIDER_CLEANUP",
        "CLEANUP_KEEP_PACKAGES",
        "STF_FORWARD_ALLOW",
        "STF_CONNECT_TLS",
        "STF_CONNECT_ALLOWLIST",
        "STF_CONNECT_ALLOW",
        "STF_CONNECT_PROXY_FROM",
        "WDA_BIND_ADDRESS",
        "SHARE_WDA_LOG",
        "DDI_DOWNLOAD",
        "DDI_DIR",
    ),
    "RELAXED_SECURITY": f"APPIUM_RELAXED_SECURITY {SETTINGS} (README.md#appium-security)",
    "ADB_SHELL": f"APPIUM_ADB_SHELL {SETTINGS} (README.md#appium-security)",
    "CHROMEDRIVER_AUTODOWNLOAD": f"APPIUM_CHROMEDRIVER_AUTODOWNLOAD {SETTINGS} (README.md#appium-security)",
    "CONNECTOR_PEERS": f"CONNECTOR_PEER_FILTER {SETTINGS} (README.md#docker-network)",
    "HOST_SSH_USER": f"SIMULATOR_USER {SETTINGS} (README.md#ios-simulators)",
    "USBMUXD_SOCKET_ADDRESS": f"{FARM} (USBMUXD_SOCKET_ADDRESS {SETTINGS} on macOS)",
    # the wiring of the containers of a device
    "HOST_OS": FARM,
    "CONNECT_TO_GRID": FARM,
    "DEFAULT_CAPABILITIES": FARM,
    "APPIUM_CLI": FARM,
    "TASK_LOG": FARM,
    "WDA_HOST": FARM,
    "WDA_PORT": FARM,
    "WIRELESS": FARM,
    "GO_IOS_AGENT_HOST": FARM,
    "STF_PROVIDER_ADB_HOST": FARM,
    "STF_PROVIDER_ADB_PORT": FARM,
    "ADB_SERVER_SOCKET": FARM,
    "REMOTE_ADB_HOST": FARM,
    "HOST_SSH_HOST": FARM,
    "HOST_SSH_PORT": FARM,
    "HOST_SSH_KEY": FARM,
    "HOST_SSH_PROXY_PORT": FARM,
    # zebrunner-farm sets it for STF, the connector takes it as a setting
    "WDA_WAIT_TIMEOUT": (FARM, ["STF_ENV"]),
    # the images
    **{
        name: IMAGE
        for name in (
            "PATH",
            "HOME",
            "HOSTNAME",
            "JAVA_HOME",
            "ANDROID_HOME",
            "APPIUM_HOME",
            "NODE_PATH",
            "APPIUM_CONFIG_DIR",
            "APPIUM_APPS_DIR",
            "LOG_DIR",
            "LOG_FILE",
            "IMAGE_VERSION",
            "MJPEG_PORT",
            "BROADCAST_HOST",
            "BROADCAST_PORT",
            "BROADCAST_LOCK",
            "CHROMEDRIVER_PORT",
            "ANDROID_DEVTOOLS_PORT",
            "USBMUXD_PORT",
            "STF_PROVIDER_VNC_PORT",
            "WDA_LOG_FILE",
            "PLAYWRIGHT_BROWSERS_PATH",
            "RECORDING_INFO_DIR",
            "SIMULATOR_SSH_KEY",
        )
    },
}


class EnvError(Exception):
    pass


def owner(name, setting):
    """The owner of the variable in the map of the setting, None when the map may have it."""
    value = OWNED.get(name)
    if isinstance(value, tuple):
        return value[0] if setting in value[1] else None
    return value


def text_of(value):
    """The value of the env file: true/false, the number or the string as they are; None for a value that is not one."""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float, str)):
        text = str(value)
        return None if any(char in text for char in "\n\r\0") else text
    return None


def map_problems(where, setting, variables):
    """The problems of a map of variables (None is an empty map)."""
    if variables is None:
        return []
    if not isinstance(variables, dict):
        return [f"{where} is not a map of variables (NAME: value)"]
    problems = []
    for name, value in variables.items():
        if not isinstance(name, str) or not NAME.fullmatch(name):
            problems.append(
                f"{where}: '{name}' is not the name of a variable: A-Z, 0-9 and '_', the first one a letter"
            )
        elif owner(name, setting):
            problems.append(f"{where}: {name} is owned by the agent, it comes from {owner(name, setting)}")
        elif value is not None and text_of(value) is None:
            problems.append(
                f"{where}: the value of {name} is not one line of text: a string, a number or true/false (empty: the "
                "default of the image)"
            )
    return problems


def label(device):
    return str(device.get("name", device.get("id", "?")))


def device_setting(device, container):
    """The setting of the map of the container of the device (its connector: of its OS)."""
    if container == "connector":
        return "IOS_CONNECTOR_ENV" if device.get("os") == "ios" else "ANDROID_CONNECTOR_ENV"
    return next(setting for setting, key, _ in MAPS if key == container)


def problems_of(settings, devices):
    problems = []
    for setting, _, _ in MAPS:
        problems += map_problems(f"{setting}_DEFAULTS", setting, settings.get(f"{setting}_DEFAULTS"))
        problems += map_problems(f"{setting} {SETTINGS}", setting, settings.get(setting))
    for device in devices or []:
        env = device.get("env") if isinstance(device, dict) else None
        if env is None:
            continue
        where = f"env of device '{label(device)}' in config/devices.yml"
        if not isinstance(env, dict) or any(key not in CONTAINERS for key in env):
            problems.append(f"{where} is not a map of its containers: {', '.join(CONTAINERS)}")
            continue
        for container, variables in env.items():
            setting = device_setting(device, container)
            problems += map_problems(f"env.{container} of device '{label(device)}'", setting, variables)
    return problems


def merged(base, variables, source):
    """The variables of base with the ones of the map over them, {name: (value, source)}; an empty value drops one."""
    result = dict(base)
    for name, value in (variables or {}).items():
        if value is None:
            result.pop(name, None)
        else:
            result[name] = (text_of(value), source)
    return result


def farm_variables(settings, setting):
    return merged(merged({}, settings.get(f"{setting}_DEFAULTS"), "default"), settings.get(setting), "farm")


def device_name(device):
    """The name of mcloud-devices.txt: trimmed, the spaces as '_'."""
    return re.sub(r"\s+", "_", str(device.get("name", "")).strip())


def device_file(device, container):
    """The env file of a container of the device: the name of the container (device-<name>-<id>-<container>)."""
    return f"device-{device_name(device)}-{str(device.get('id', '')).strip()}-{container}.env"


def file_text(head, variables):
    lines = [f"# {line}" for line in head]
    for name in sorted(variables):
        value, source = variables[name]
        lines += [f"# source: {source}", f"{name}={value}"]
    return "\n".join(lines) + "\n"


def render(settings, devices):
    """The env files: {file: text}."""
    files = {}
    for setting, key, file in MAPS:
        files[file] = file_text(
            [
                f"The variables of the {key} containers of the devices without variables of their own",
                f"(README.md#container-variables): {setting}_DEFAULTS of the agent and {setting} {SETTINGS},",
                "rendered by ./zebrunner.sh ansible: do not change them here. zebrunner-farm passes the file to",
                "docker run --env-file, which takes every value as it is, without quotes.",
            ],
            farm_variables(settings, setting),
        )
    for device in devices or []:
        for container, variables in (device.get("env") or {}).items():
            if not variables:
                continue
            setting = device_setting(device, container)
            files[device_file(device, container)] = file_text(
                [
                    f"The variables of the {container} container of the device {device_name(device)}",
                    f"(README.md#container-variables): {setting}_DEFAULTS of the agent, {setting} {SETTINGS}",
                    f"and env.{container} {DEVICE}, rendered by ./zebrunner.sh ansible: do not change them here.",
                    "zebrunner-farm passes the file to docker run --env-file, which takes every value as it is.",
                ],
                merged(farm_variables(settings, setting), variables, "device"),
            )
    return files


def listing(variables):
    return ", ".join(f"{name}={value} ({source})" for name, (value, source) in sorted(variables.items()))


def report(settings, devices, folder):
    """doctor: `<ok|info|warn> <message>` lines of the variables and of the deployed env files."""
    lines = []
    for setting, key, _ in MAPS:
        variables = farm_variables(settings, setting)
        if variables:
            lines.append(f"info {key} ({setting}): {listing(variables)}")
    for device in devices or []:
        for container, variables in (device.get("env") or {}).items():
            if not variables:
                continue
            own = merged({}, variables, "device")
            dropped = sorted(name for name, value in variables.items() if value is None)
            text = listing(own) + (", " if own and dropped else "") + ", ".join(f"{n} dropped" for n in dropped)
            lines.append(f"info {device_name(device)} {container} (env {DEVICE}): {text}")
    if not folder:
        return lines
    files = render(settings, devices)
    if not os.path.isdir(folder):
        lines.append(f"warn the variables of the containers are not deployed ({folder})")
        return lines
    deployed = {}
    try:
        for name in os.listdir(folder):
            if FILES.fullmatch(name):
                with open(os.path.join(folder, name), encoding="utf-8") as file:
                    deployed[name] = file.read()
    except OSError as err:
        lines.append(f"warn the variables of the containers ({folder}) are not readable: {err.strerror}")
        return lines
    changed = sorted(name for name in set(files) | set(deployed) if files.get(name) != deployed.get(name))
    if changed:
        lines.append(f"warn zebrunner-farm is deployed with other variables of the containers: {', '.join(changed)}")
    else:
        lines.append(f"ok zebrunner-farm is deployed with the current variables of the containers ({folder})")
    return lines


def load_yaml(path):
    # the deploy needs no PyYAML
    import yaml

    try:
        with open(path, encoding="utf-8") as file:
            data = yaml.safe_load(file)
    except OSError as err:
        raise EnvError(f"{path}: {err.strerror}") from err
    except yaml.YAMLError as err:
        raise EnvError(f"{path} is not valid YAML: {err}") from err
    if data is None:
        return {}
    if not isinstance(data, dict):
        raise EnvError(f"{path} is not a mapping of settings")
    return data


def devices_of(data):
    devices = data.get("devices") if isinstance(data, dict) else None
    if devices is None:
        return []
    if not isinstance(devices, list) or not all(isinstance(device, dict) for device in devices):
        raise EnvError("devices: is not a list of the settings of the devices")
    return devices


def main(args):
    command = args[0] if args else ""
    if command in ("check", "render") and len(args) == 1:
        data = json.load(sys.stdin)
        settings, devices = data.get("settings") or {}, devices_of(data)
        problems = problems_of(settings, devices)
        if problems:
            print("\n".join(problems))
            return 1
        if command == "check":
            print("The variables of the containers are valid.")
        else:
            print(json.dumps(render(settings, devices)))
    elif command == "file" and len(args) >= 4:
        settings = {}
        for path in args[3:]:
            settings.update(load_yaml(path))
        devices = devices_of(load_yaml(args[1]))
        problems = problems_of(settings, devices)
        if problems:
            print("\n".join(problems))
            return 1
        lines = report(settings, devices, args[2])
        if lines:
            print("\n".join(lines))
    elif command == "owned" and len(args) <= 2:
        settings = [args[1]] if len(args) == 2 else [setting for setting, _, _ in MAPS]
        for name in sorted(OWNED):
            owners = [owner(name, setting) for setting in settings if owner(name, setting)]
            if owners:
                print(f"{name} {owners[0]}")
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except EnvError as err:
        print(err)
        sys.exit(1)
