"""serve 시작 안내용 네트워크 정보 (Mac의 .local 이름과 LAN IPv4 주소)."""

import ipaddress
import re
import shutil
import subprocess


def local_hostname() -> str | None:
    """`scutil --get LocalHostName` 기반 Bonjour 이름 (예: my-mac.local). macOS가 아니면 None."""
    if not shutil.which("scutil"):
        return None
    try:
        out = subprocess.run(
            ["scutil", "--get", "LocalHostName"],
            capture_output=True,
            text=True,
            timeout=3,
            check=False,
        )
    except (subprocess.TimeoutExpired, OSError):
        return None
    name = out.stdout.strip()
    return f"{name}.local" if out.returncode == 0 and name else None


def lan_ipv4_addresses() -> list[str]:
    """루프백·링크로컬을 뺀 이 기기의 IPv4 주소들 (ifconfig 출력 파싱)."""
    try:
        out = subprocess.run(
            ["ifconfig"], capture_output=True, text=True, timeout=3, check=False
        ).stdout
    except (subprocess.TimeoutExpired, OSError):
        return []
    addresses: list[str] = []
    for match in re.finditer(r"\binet (\d+\.\d+\.\d+\.\d+)", out):
        ip = ipaddress.ip_address(match.group(1))
        if ip.is_loopback or ip.is_link_local:
            continue
        if match.group(1) not in addresses:
            addresses.append(match.group(1))
    return addresses
