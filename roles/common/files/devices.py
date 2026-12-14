#!/usr/bin/env python3
"""The checks of the devices of config/devices.yml (README.md#run-ansible-playbook), the same for the deploy and doctor.

  devices.py dedup <linux|macos>          the ids and the names of the devices of stdin (JSON) are unique
  devices.py validate <linux|macos>       the settings, the host ports and the connections of the devices of stdin
  devices.py ports <linux|macos> <DEVICE_PORTS> <deployed devices file>
                                          the devices of stdin with the ports missing in their settings taken from
                                          DEVICE_PORTS (README.md#port-pool), as JSON: {"devices": [...],
                                          "messages": [...]}
  devices.py file <linux|macos> <file> [<DEVICE_PORTS> <deployed devices file>]
                                          both checks of the devices: of the YAML file, prints their number

The checks print their result: a success line, or the problems of the first failed group of checks with exit code 1.
The roles run them with the python of ansible (the devices as JSON on stdin), doctor with a python with PyYAML.
"""

import json
import re
import sys

CONNECTIONS = {
    "linux": ["usb", "wireless", "android-sim", "proxy"],
    "macos": ["usb", "wireless", "android-sim", "ios-sim", "proxy"],
}


# the ids, names and locations go into the names of the containers, the volumes, the udev symlinks and the
# systemd units, mcloud-devices.txt ('|' separated fields) and the device patterns of zebrunner-farm (' ' or ',')
VALUE = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]*")
# STF of Android takes the ports of a device from min_port-max_port in a group of 4 (lib/units/provider of stf),
# without the fixed connect_port (lib/util/zebrunner-connect-port.ts of stf)
STF_PORTS = 4
# the ports of DEVICE_PORTS for a device: appium_port, then min_port-max_port with the screen, connect_port (the
# second one by default) and the STF_PORTS of Android
POOL_BLOCK = 2 + STF_PORTS
STF_KEYS = ("appium_port", "min_port", "max_port")


class DevicesError(Exception):
    pass


def to_int(value):
    """The int filter of Jinja: the number of the value, 0 when it is not one."""
    try:
        return int(value)
    except (TypeError, ValueError):
        try:
            return int(float(value))
        except (TypeError, ValueError):
            return 0


def text(device, key, default=""):
    """The `default('') | string` of Jinja: a defined None is 'None'."""
    return str(device[key]) if key in device else default


def connection(device):
    return text(device, "connection", "usb").lower()


def label(device):
    return str(device.get("name", device.get("id", "?")))


def unique(values):
    return list(dict.fromkeys(values))


def device_id(device):
    """The id of mcloud-devices.txt: trimmed."""
    return str(device.get("id", "")).strip()


def device_name(device):
    """The name of mcloud-devices.txt: trimmed, the spaces as '_'."""
    return re.sub(r"\s+", "_", str(device.get("name", "")).strip())


def dedup(devices):
    """The ids and the names of mcloud-devices.txt used by more than one device."""
    ids = [device_id(device) for device in devices]
    names = [device_name(device) for device in devices]
    dup_ids = [value for value in unique(ids) if ids.count(value) > 1]
    dup_names = [value for value in unique(names) if names.count(value) > 1]
    if dup_ids or dup_names:
        return [f"Duplicate devices found! Duplicate IDs: {dup_ids} Duplicate Names: {dup_names}"]
    return []


def settings_problems(devices, farm_os):
    adb_port = farm_os == "macos"
    problems = []
    for device in devices:
        valid = (
            "id" in device
            and "name" in device
            and device.get("os") in ("android", "ios")
            and all(key in device for key in ("appium_port", "min_port", "max_port"))
            and 0 < to_int(device["appium_port"]) < 65536
            and 0 < to_int(device["min_port"]) <= to_int(device["max_port"]) < 65536
            and (
                "connect_port" not in device
                or (device["os"] == "android" and 1023 < to_int(device["connect_port"]) < 65536)
            )
            and (not adb_port or "adb_port" in device or device["os"] != "android" or connection(device) != "usb")
        )
        if not valid:
            obligatory = ", adb_port for a USB Android device" if adb_port else ""
            problems.append(
                f"Invalid settings of device '{label(device)}': id, name, os (android or ios), appium_port, min_port "
                f"and max_port are obligatory{obligatory}; ports are 1-65535 and min_port is not greater than "
                "max_port; connect_port is of an Android device only, 1024-65535. DEVICE_PORTS of "
                "config/settings.yml assigns the ports left out (README.md#port-pool)."
            )
            continue
        values = {"id": device_id(device), "name": device_name(device), "location": text(device, "location")}
        invalid = [
            f"{key} '{value}'"
            for key, value in values.items()
            if (value or key != "location") and not VALUE.fullmatch(value)
        ]
        if invalid:
            problems.append(
                f"Invalid {', '.join(invalid)} of device '{label(device)}': letters, digits, '_', '.' and '-', the "
                "first one a letter or a digit (the spaces of a name become '_'); a wireless Android device at "
                "ip:port has its id without ':' and the address in address."
            )
        if "allow_reboot" in device and (
            not isinstance(device["allow_reboot"], bool)
            or (device["os"] == "ios" and connection(device) not in ("usb", "wireless"))
        ):
            problems.append(
                f"Invalid allow_reboot of device '{label(device)}': true or false, of an Android device or of an iOS "
                "device with the usb or wireless connection."
            )
        if "unavailable_timeout" in device and (
            isinstance(device["unavailable_timeout"], bool)
            or not isinstance(device["unavailable_timeout"], int)
            or device["unavailable_timeout"] < 0
            or device["os"] != "ios"
            or connection(device) not in ("usb", "wireless")
        ):
            problems.append(
                f"Invalid unavailable_timeout of device '{label(device)}': the seconds (0 or more, 0: forever), of an "
                "iOS device with the usb or wireless connection (DEVICE_UNAVAILABLE_TIMEOUT of its connector)."
            )
        ports = range(to_int(device["min_port"]), to_int(device["max_port"]) + 1)
        needed = STF_PORTS + (1 if "connect_port" in device and to_int(device["connect_port"]) in ports else 0)
        if device["os"] == "android" and len(ports) < needed:
            problems.append(
                f"The range min_port-max_port of device '{label(device)}' has {len(ports)} ports: STF of an Android "
                f"device needs {STF_PORTS} besides connect_port."
            )
    return problems


def own_ports(device):
    """appium_port, min_port-max_port and a connect_port out of the range: the ports published on the host."""
    ports = list(range(to_int(device["min_port"]), to_int(device["max_port"]) + 1))
    connect = [to_int(device["connect_port"])] if "connect_port" in device else []
    return [to_int(device["appium_port"])] + ports + [port for port in connect if port not in ports], ports + connect


def ports_problems(devices):
    published = [own_ports(device)[0] for device in devices]
    problems = []
    for index, device in enumerate(devices):
        others = [port for i, ports in enumerate(published) if i != index for port in ports]
        shared = [port for port in unique(published[index]) if port in others]
        appium = to_int(device["appium_port"])
        if appium in own_ports(device)[1] and appium not in shared:
            shared.append(appium)
        if shared:
            problems.append(
                f"Host ports {shared} of device '{device['name']}' are used by another device "
                "or by both its appium_port and min_port-max_port range or connect_port."
            )
    return problems


def connection_problems(devices, farm_os):
    problems = []
    for device in devices:
        kind = connection(device)
        address = len(text(device, "address")) > 0
        valid = kind in CONNECTIONS[farm_os] and (kind != "android-sim" or device["os"] == "android")
        if farm_os == "linux":
            valid = valid and (kind != "proxy" or device["os"] == "ios")
            valid = valid and (kind not in ("wireless", "proxy") or device["os"] == "android" or address)
            reason = (
                "usb, wireless (an iOS device needs address, its IP), android-sim (an Android emulator started outside "
                "the farm, address is its adb address) or proxy (iOS, needs address where its WebDriverAgent is "
                "published); the iOS simulators (ios-sim) run on a macOS host only."
            )
        else:
            valid = valid and (kind not in ("ios-sim", "proxy") or device["os"] == "ios")
            valid = valid and (kind != "ios-sim" or len(text(device, "wda_port")) > 0)
            valid = valid and (kind != "proxy" or address)
            reason = (
                "usb, wireless, android-sim (an Android emulator started outside the farm, address is its adb "
                "address), ios-sim (an iOS simulator of the host, needs wda_port: the unique port of its "
                "WebDriverAgent on the host, or DEVICE_PORTS) or proxy (iOS, needs address where its WebDriverAgent "
                "is published)."
            )
        if not valid:
            problems.append(f"Invalid connection '{kind}' of device '{device['name']}': {reason}")
    return problems


def host_ports_problems(devices):
    """macOS: the WebDriverAgent ports of the iOS simulators and the adb forwards of the USB Android devices."""
    host_ports = []
    for device in devices:
        if connection(device) == "ios-sim":
            wda_port = to_int(device.get("wda_port", 0))
            host_ports += [wda_port, to_int(device.get("mjpeg_port", wda_port + 1))]
        elif connection(device) == "usb" and device["os"] == "android":
            host_ports.append(to_int(device["adb_port"]))
    published = {port for device in devices for port in own_ports(device)[0]}
    if len(host_ports) != len(set(host_ports)) or set(host_ports) & published:
        return [
            f"The host ports {host_ports} of the iOS simulators (wda_port, mjpeg_port) and of the USB Android devices "
            "(adb_port) must be unique and not used by appium_port or min_port-max_port of the devices."
        ]
    return []


def validate(devices, farm_os):
    """The problems of the first failed group of checks, in the order of the deploy."""
    groups = [
        lambda: settings_problems(devices, farm_os),
        lambda: ports_problems(devices),
        lambda: connection_problems(devices, farm_os),
    ]
    if farm_os == "macos":
        groups.append(lambda: host_ports_problems(devices))
    for group in groups:
        problems = group()
        if problems:
            return problems
    return []


def pool_of(value):
    """The ports of DEVICE_PORTS ('<first>-<last>'), None when empty: the ports are the settings of the devices."""
    setting = "" if value is None else str(value).strip()
    if not setting:
        return None
    match = re.fullmatch(r"([0-9]+)\s*-\s*([0-9]+)", setting)
    if not match or not 1024 <= int(match[1]) <= int(match[2]) < 65536:
        raise DevicesError(
            f"DEVICE_PORTS '{setting}' of config/settings.yml is not a range of ports <first>-<last> in 1024-65535, "
            "e.g. 7400-7999 (README.md#port-pool)."
        )
    return range(int(match[1]), int(match[2]) + 1)


def load_deployed(path):
    """The fields of the devices of the last deploy (mcloud-devices.txt) by their id, none before the first one."""
    try:
        with open(path, encoding="utf-8") as file:
            lines = file.read().splitlines()
    except OSError:
        return {}
    deployed = {}
    for line in lines:
        if line.startswith("#") or "=" not in line:
            continue
        fields = dict(part.split("=", 1) for part in line.split("|") if "=" in part)
        if fields.get("id"):
            deployed[fields["id"]] = fields
    return deployed


def held_ports(device, farm_os):
    """The host ports the settings of the device take: the pool never gives them to another device."""
    ports = [to_int(device.get(key)) for key in ("appium_port", "connect_port") if key in device]
    if "min_port" in device and "max_port" in device:
        ports += range(to_int(device["min_port"]), to_int(device["max_port"]) + 1)
    if farm_os == "macos" and "adb_port" in device:
        ports.append(to_int(device["adb_port"]))
    if farm_os == "macos" and connection(device) == "ios-sim" and "wda_port" in device:
        wda_port = to_int(device["wda_port"])
        ports += [wda_port, to_int(device.get("mjpeg_port", wda_port + 1))]
    return [port for port in ports if port > 0]


def missing_groups(device, farm_os):
    """The ports the settings of the device leave out: (keys, number of consecutive ports) of each group."""
    groups = []
    if not any(key in device for key in STF_KEYS):
        groups.append((STF_KEYS, POOL_BLOCK))
    if (
        farm_os == "macos"
        and device.get("os") == "android"
        and connection(device) == "usb"
        and "adb_port" not in device
    ):
        groups.append((("adb_port",), 1))
    if farm_os == "macos" and connection(device) == "ios-sim" and "wda_port" not in device:
        keys = ("wda_port",) if "mjpeg_port" in device else ("wda_port", "mjpeg_port")
        groups.append((keys, len(keys)))
    return groups


def group_values(keys, first):
    """The settings of a group of ports from its first port."""
    if keys == STF_KEYS:
        return {"appium_port": first, "min_port": first + 1, "max_port": first + POOL_BLOCK - 1}
    return {key: first + index for index, key in enumerate(keys)}


def group_ports(keys, values):
    """The host ports of the settings of a group."""
    if keys == STF_KEYS:
        return [values["appium_port"]] + list(range(values["min_port"], values["max_port"] + 1))
    return list(values.values())


def deployed_values(keys, fields):
    """The settings of a group of the last deploy of the device, None when it had not all of them."""
    values = {key: to_int(fields.get(key)) for key in keys}
    if keys == ("wda_port", "mjpeg_port") and values["wda_port"] > 0 and values["mjpeg_port"] == 0:
        values["mjpeg_port"] = values["wda_port"] + 1
    if any(value <= 0 for value in values.values()):
        return None
    if keys == STF_KEYS and values["min_port"] > values["max_port"]:
        return None
    return values


def free_first(pool, used, size, from_end):
    """The first port of the first free consecutive ports of the pool (the last ones from_end), None without them."""
    starts = range(pool.start, pool.stop - size + 1)
    for first in reversed(starts) if from_end else starts:
        if not any(port in used for port in range(first, first + size)):
            return first
    return None


def describe(values):
    if "appium_port" in values:
        return f"appium_port {values['appium_port']}, min_port-max_port {values['min_port']}-{values['max_port']}"
    return ", ".join(f"{key} {value}" for key, value in values.items())


def assign_ports(devices, farm_os, pool, deployed):
    """The devices with the ports their settings leave out taken from the pool, and the messages of the new ports.

    A device keeps the ports of its last deploy (the running containers have them) while they are in the pool and no
    other device takes them; the other ones take the first free consecutive ports, adb_port and wda_port the last ones,
    so the blocks of appium_port and min_port-max_port stay together."""
    if pool is None:
        return devices, []
    devices = [dict(device) for device in devices]
    used = {port for device in devices for port in held_ports(device, farm_os)}
    pending = []
    for device in devices:
        fields = deployed.get(device_id(device), {})
        for keys, size in missing_groups(device, farm_os):
            values = deployed_values(keys, fields)
            ports = group_ports(keys, values) if values else []
            # connect_port of the settings may be one of min_port-max_port of its device
            own = {to_int(device["connect_port"])} if keys == STF_KEYS and "connect_port" in device else set()
            if ports and all(port in pool and (port not in used or port in own) for port in ports):
                device.update(values)
                used.update(ports)
            else:
                pending.append((device, keys, size, values))
    messages = []
    for device, keys, size, before in pending:
        first = free_first(pool, used, size, from_end=keys != STF_KEYS)
        if first is None:
            raise DevicesError(
                f"DEVICE_PORTS {pool.start}-{pool.stop - 1} of config/settings.yml has no {size} free consecutive "
                f"ports for device '{label(device)}': a larger range, or the ports in config/devices.yml "
                "(README.md#port-pool)."
            )
        values = group_values(keys, first)
        device.update(values)
        used.update(range(first, first + size))
        if before:
            messages.append(
                f"The ports of device '{label(device)}' changed from {describe(before)} to {describe(values)}: its "
                f"running containers keep the earlier ones until zebrunner-farm restart {device_name(device)}."
            )
        else:
            messages.append(f"Device '{label(device)}' takes {describe(values)} of DEVICE_PORTS.")
    return devices, messages


def devices_of(data):
    if data is None:
        return []
    if not isinstance(data, list) or not all(isinstance(device, dict) for device in data):
        raise DevicesError("devices: is not a list of the settings of the devices")
    return data


def load_file(path):
    # the checks of the deploy need no PyYAML
    import yaml

    try:
        with open(path, encoding="utf-8") as file:
            data = yaml.safe_load(file) or {}
    except OSError as err:
        raise DevicesError(f"{path}: {err.strerror}") from err
    except yaml.YAMLError as err:
        raise DevicesError(f"{path} is not valid YAML: {err}") from err
    if not isinstance(data, dict):
        raise DevicesError(f"{path} is not a mapping of settings")
    return devices_of(data.get("devices"))


def main(args):
    if len(args) < 2 or args[1] not in CONNECTIONS:
        print(__doc__, file=sys.stderr)
        return 2
    command, farm_os = args[0], args[1]
    if command in ("dedup", "validate") and len(args) == 2:
        devices = devices_of(json.load(sys.stdin))
        if command == "dedup":
            problems, success = dedup(devices), "All device IDs and names are unique."
        else:
            problems, success = validate(devices, farm_os), f"The settings of the {len(devices)} devices are valid."
    elif command == "ports" and len(args) == 4:
        devices, messages = assign_ports(
            devices_of(json.load(sys.stdin)), farm_os, pool_of(args[2]), load_deployed(args[3])
        )
        print(json.dumps({"devices": devices, "messages": messages}))
        return 0
    elif command == "file" and len(args) in (3, 5):
        devices = load_file(args[2])
        problems = dedup(devices)
        if not problems and len(args) == 5:
            devices = assign_ports(devices, farm_os, pool_of(args[3]), load_deployed(args[4]))[0]
        problems, success = problems or validate(devices, farm_os), str(len(devices))
    else:
        print(__doc__, file=sys.stderr)
        return 2
    print("\n".join(problems) if problems else success)
    return 1 if problems else 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (DevicesError, ValueError) as err:
        print(err)
        sys.exit(1)
