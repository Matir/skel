#!/usr/bin/env python3
import argparse
import socket
import struct
import sys

MAX_BANNER_LINES = 100
MAX_BANNER_BYTES = 65536
MAX_PACKET_LENGTH = 256 * 1024  # RFC 4253 §6.1 requires at least 35,000 bytes

PQC_OPTIONS = {
    'mlkem768x25519-sha256': 'ML-KEM-768 + X25519 hybrid (RFC 10042 / OpenSSH 10.0+)',
    'mlkem768nistp256-sha256': 'ML-KEM-768 + NIST P-256 hybrid (RFC 10042)',
    'mlkem1024nistp384-sha384': 'ML-KEM-1024 + NIST P-384 hybrid (RFC 10042)',
    'sntrup761x25519-sha512': 'Streamlined NTRU Prime 761 + X25519 hybrid standardized (RFC 9941)',
    'sntrup761x25519-sha512@openssh.com': 'Streamlined NTRU Prime 761 + X25519 hybrid legacy (OpenSSH 9.0+)',
}

PSEUDO_ALGORITHMS = {
    'ext-info-s',
    'kex-strict-s-v00@openssh.com',
    'kex-strict-s',
}


class ProtocolError(Exception):
    """Raised when the remote peer sends an invalid or unsupported SSH response."""


def format_target(host, port):
    return f"[{host}]:{port}" if ":" in host else f"{host}:{port}"


def validate_port(port):
    if not 1 <= port <= 65535:
        raise ValueError(f"port must be between 1 and 65535 (got {port})")
    return port


def parse_host_port(target, default_port):
    if not target:
        raise ValueError("empty host")

    if target.startswith("["):
        end_bracket = target.find("]")
        if end_bracket == -1:
            raise ValueError("missing closing ']' in bracketed host")
        host = target[1:end_bracket]
        if not host:
            raise ValueError("empty host inside brackets")
        rest = target[end_bracket + 1:]
        if not rest:
            return host, default_port
        if not rest.startswith(":"):
            raise ValueError(f"unexpected trailing characters {rest!r}")
        port = validate_port(int(rest[1:]))
        return host, port

    colon_count = target.count(":")
    if colon_count == 1:
        host, port_str = target.rsplit(":", 1)
        if not host:
            raise ValueError("empty host before ':'")
        port = validate_port(int(port_str))
        return host, port

    # Plain hostname/IPv4 (0 colons) or bare IPv6 literal (>1 colons)
    return target, default_port


def recv_exact(sock, length):
    data = bytearray()
    while len(data) < length:
        chunk = sock.recv(length - len(data))
        if not chunk:
            return None
        data.extend(chunk)
    return bytes(data)


def read_server_banner(sock):
    total_bytes = 0
    for _ in range(MAX_BANNER_LINES):
        line = bytearray()
        while True:
            chunk = sock.recv(1)
            if not chunk:
                break
            total_bytes += 1
            if total_bytes > MAX_BANNER_BYTES:
                raise ProtocolError("Server banner exceeded maximum size.")
            line.extend(chunk)
            if chunk == b"\n":
                break

        if not line:
            raise ProtocolError("Connection closed before SSH identification string.")

        line_str = line.decode('utf-8', errors='ignore').strip()
        if line_str.startswith("SSH-"):
            if not line.endswith(b"\n"):
                raise ProtocolError("Incomplete SSH identification string.")
            return line_str

        if not line.endswith(b"\n"):
            raise ProtocolError("Connection closed before SSH identification string.")

    raise ProtocolError(f"No SSH identification string received within {MAX_BANNER_LINES} lines.")


def read_name_list(data, current_idx):
    if len(data) < current_idx + 4:
        raise ProtocolError("Truncated SSH_MSG_KEXINIT name-list length.")
    length = struct.unpack(">I", data[current_idx:current_idx + 4])[0]
    start = current_idx + 4
    end = start + length
    if len(data) < end:
        raise ProtocolError("Truncated SSH_MSG_KEXINIT name-list data.")
    name_list_str = data[start:end].decode('utf-8', errors='ignore')
    return name_list_str, end


def check_ssh_pqc(host, port=22, timeout=5, quiet=False, fail_only=False, pqc_only=False):
    target = format_target(host, port)

    # Quiet mode formatting suppresses headers and full lists
    if not quiet:
        print(f"\n{'='*60}\n[*] Scanning: {target}\n{'='*60}")

    try:
        # Establish TCP connection
        sock = socket.create_connection((host, port), timeout=timeout)
    except Exception as e:
        if not quiet:
            print(f"[-] Connection failed to {target} - {e}")
        else:
            print(f"{target} - CONNECTION_FAILED")
        return False

    try:
        # 1. Active Client Banner Transmission (prevents intermediate gateway/proxy timeouts)
        client_banner = b"SSH-2.0-Python_PQC_Check\r\n"
        sock.sendall(client_banner)

        # 2. Read Server Identification String (Banner), skipping RFC 4253 §4.2 pre-banner lines
        banner_str = read_server_banner(sock)
        if not quiet:
            print(f"[*] Server banner: {banner_str}")

        if not banner_str.startswith(("SSH-2.0-", "SSH-1.99-")):
            raise ProtocolError(f"Unsupported SSH protocol version in banner: {banner_str}")

        # 3. Receive the server's SSH_MSG_KEXINIT packet
        packet_len_bytes = recv_exact(sock, 4)
        if packet_len_bytes is None:
            raise ProtocolError("Failed to read packet length.")

        packet_length = struct.unpack(">I", packet_len_bytes)[0]
        if packet_length < 2 or packet_length > MAX_PACKET_LENGTH:
            raise ProtocolError(f"Invalid SSH packet length: {packet_length}.")

        packet_data = recv_exact(sock, packet_length)
        if packet_data is None:
            raise ProtocolError("Incomplete packet received.")

        # Parse payload
        padding_length = packet_data[0]
        if padding_length >= packet_length - 1:
            raise ProtocolError(
                f"Invalid SSH padding length ({padding_length}) for packet length {packet_length}."
            )
        payload = packet_data[1 : packet_length - padding_length]

        if payload[0] != 20:
            raise ProtocolError(f"Expected SSH_MSG_KEXINIT (20), but got message type {payload[0]}.")

        if len(payload) < 17:
            raise ProtocolError("Truncated SSH_MSG_KEXINIT payload.")

        idx = 17  # 1 (msg type) + 16 (cookie)
        kex_algorithms_str, idx = read_name_list(payload, idx)
        kex_algorithms = [k for k in kex_algorithms_str.split(',') if k]

        pqc_found = []
        non_pqc_found = []

        if not quiet:
            print("\n[+] Supported Key Exchange (KEX) Algorithms offered by server:")

        for kex in kex_algorithms:
            if kex in PQC_OPTIONS:
                pqc_found.append(kex)
                if not quiet:
                    print(f"  * {kex:<45} - {PQC_OPTIONS[kex]} [PQC DETECTED]")
            elif kex in PSEUDO_ALGORITHMS:
                if not quiet:
                    print(f"    {kex:<45} - SSH signaling pseudo-algorithm [IGNORED]")
            else:
                non_pqc_found.append(kex)
                if not quiet:
                    if pqc_only:
                        print(f"  ! {kex:<45} - [NON-PQC]")
                    else:
                        print(f"    {kex}")

        passed = bool(pqc_found) and (not pqc_only or not non_pqc_found)

        if not quiet:
            print("-" * 60)
            if pqc_only:
                if passed:
                    print(f"[+] SUCCESS: {host} only advertises Post-Quantum Cryptography (PQC) Key Exchange!")
                    print(f"    Detected PQC algorithm(s): {', '.join(pqc_found)}")
                elif pqc_found:
                    print(f"[-] FAIL: {host} advertises non-PQC key exchange algorithms alongside PQC.")
                    print(f"    Detected PQC algorithm(s): {', '.join(pqc_found)}")
                    print(f"    Non-PQC algorithm(s): {', '.join(non_pqc_found)}")
                else:
                    print(f"[-] WARNING: No post-quantum key exchange algorithms were advertised by {host}.")
                    print("    The server only supports classical key exchange algorithms.")
            elif passed:
                print(f"[+] SUCCESS: {host} supports Post-Quantum Cryptography (PQC) Key Exchange!")
                print(f"    Detected PQC algorithm(s): {', '.join(pqc_found)}")
            else:
                print(f"[-] WARNING: No post-quantum key exchange algorithms were advertised by {host}.")
                print("    The server only supports classical key exchange algorithms.")
        else:
            # Handle Quiet / Ultra-quiet output
            if pqc_only:
                if passed:
                    if not fail_only:
                        print(f"{target} - PQC_ONLY (Algorithms: {', '.join(pqc_found)})")
                elif pqc_found:
                    print(f"{target} - NON_PQC_ALLOWED (Non-PQC: {', '.join(non_pqc_found)})")
                else:
                    print(f"{target} - UNSUPPORTED")
            elif passed:
                if not fail_only:
                    print(f"{target} - SUPPORTED (Algorithms: {', '.join(pqc_found)})")
            else:
                print(f"{target} - UNSUPPORTED")

        return passed

    except ProtocolError as e:
        if not quiet:
            print(f"[-] {e}")
        else:
            print(f"{target} - PROTOCOL_ERROR")
        return False
    except Exception as e:
        if not quiet:
            print(f"[-] Error parsing SSH KEX exchange: {e}")
        else:
            print(f"{target} - ERROR ({e})")
        return False
    finally:
        sock.close()


def _argparse_port(value):
    try:
        return validate_port(int(value))
    except ValueError as e:
        raise argparse.ArgumentTypeError(str(e))


def _argparse_timeout(value):
    try:
        timeout = float(value)
    except ValueError:
        raise argparse.ArgumentTypeError(f"invalid timeout: {value!r}")
    if timeout <= 0:
        raise argparse.ArgumentTypeError(f"timeout must be positive (got {timeout})")
    return timeout


def build_parser():
    parser = argparse.ArgumentParser(
        description="Check whether SSH servers advertise post-quantum key exchange (KEX) algorithms."
    )
    parser.add_argument(
        "-q", "--quiet",
        action="count",
        default=0,
        help="Quiet mode (-q: single-line summary; -qq: only print failures).",
    )
    parser.add_argument(
        "--pqc-only",
        action="store_true",
        help="Fail if any non-PQC key exchange algorithms are advertised.",
    )
    parser.add_argument(
        "-p", "--port",
        type=_argparse_port,
        default=22,
        help="Default SSH port when not specified per host (default: 22).",
    )
    parser.add_argument(
        "-t", "--timeout",
        type=_argparse_timeout,
        default=5.0,
        help="Socket timeout in seconds (default: 5).",
    )
    parser.add_argument(
        "hosts",
        nargs="+",
        help="Target host(s) as host, host:port, ipv6, or [ipv6]:port.",
    )
    return parser


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)

    targets = []
    for raw_host in args.hosts:
        try:
            targets.append(parse_host_port(raw_host, args.port))
        except ValueError as e:
            parser.error(f"invalid host specification {raw_host!r}: {e}")

    quiet = args.quiet >= 1
    fail_only = args.quiet >= 2

    all_passed = True
    for host, port in targets:
        if not check_ssh_pqc(
            host,
            port,
            timeout=args.timeout,
            quiet=quiet,
            fail_only=fail_only,
            pqc_only=args.pqc_only,
        ):
            all_passed = False

    return 0 if all_passed else 1


if __name__ == "__main__":
    sys.exit(main())
