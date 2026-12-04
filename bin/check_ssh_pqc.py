#!/usr/bin/env python3
import socket
import struct
import sys

def check_ssh_pqc(host, port=22, timeout=5, quiet=False, fail_only=False):
    # Quiet mode formatting suppresses headers and full lists
    if not quiet:
        print(f"\n{'='*60}\n[*] Scanning: {host}:{port}\n{'='*60}")
        
    try:
        # Establish TCP connection
        sock = socket.create_connection((host, port), timeout=timeout)
    except Exception as e:
        if not quiet:
            print(f"[-] Connection failed to {host}:{port} - {e}")
        elif not fail_only:
            # Under -q, print CONNECTION_FAILED
            print(f"{host}:{port} - CONNECTION_FAILED")
        else:
            # Under -qq, we treat connection failures as failing PQC check
            print(f"{host}:{port} - CONNECTION_FAILED")
        return

    try:
        # 1. Active Client Banner Transmission (prevents intermediate gateway/proxy timeouts)
        client_banner = b"SSH-2.0-Python_PQC_Check\r\n"
        sock.sendall(client_banner)

        # 2. Read Server Identification String (Banner)
        server_banner = b""
        while b"\n" not in server_banner:
            chunk = sock.recv(1)
            if not chunk:
                break
            server_banner += chunk
        
        banner_str = server_banner.decode('utf-8', errors='ignore').strip()
        if not quiet:
            print(f"[*] Server banner: {banner_str}")

        # 3. Receive the server's SSH_MSG_KEXINIT packet
        packet_len_bytes = sock.recv(4)
        if len(packet_len_bytes) < 4:
            if not quiet:
                print("[-] Failed to read packet length.")
            elif not fail_only:
                print(f"{host}:{port} - PROTOCOL_ERROR")
            return
        
        packet_length = struct.unpack(">I", packet_len_bytes)[0]
        
        packet_data = b""
        while len(packet_data) < packet_length:
            chunk = sock.recv(packet_length - len(packet_data))
            if not chunk:
                break
            packet_data += chunk
            
        if len(packet_data) < packet_length:
            if not quiet:
                print("[-] Incomplete packet received.")
            elif not fail_only:
                print(f"{host}:{port} - PROTOCOL_ERROR")
            return

        # Parse payload
        padding_length = packet_data[0]
        payload = packet_data[1 : packet_length - padding_length]
        
        if payload[0] != 20:
            if not quiet:
                print(f"[-] Expected SSH_MSG_KEXINIT (20), but got message type {payload[0]}")
            return
        
        idx = 17  # 1 (msg type) + 16 (cookie)
        
        def read_name_list(data, current_idx):
            if len(data) < current_idx + 4:
                return "", current_idx
            length = struct.unpack(">I", data[current_idx:current_idx+4])[0]
            start = current_idx + 4
            end = start + length
            if len(data) < end:
                return "", end
            name_list_str = data[start:end].decode('utf-8', errors='ignore')
            return name_list_str, end

        kex_algorithms_str, idx = read_name_list(payload, idx)
        kex_algorithms = kex_algorithms_str.split(',')
        
        pqc_found = []
        pqc_options = {
            'mlkem768x25519-sha256': 'ML-KEM-768 + X25519 hybrid (RFC 10042 / OpenSSH 10.0+)',
            'sntrup761x25519-sha512': 'Streamlined NTRU Prime 761 + X25519 hybrid standardized (RFC 9941)',
            'sntrup761x25519-sha512@openssh.com': 'Streamlined NTRU Prime 761 + X25519 hybrid legacy (OpenSSH 9.0+)',
        }
        
        if not quiet:
            print("\n[+] Supported Key Exchange (KEX) Algorithms offered by server:")
            
        for kex in kex_algorithms:
            if kex in pqc_options:
                pqc_found.append(kex)
                if not quiet:
                    print(f"  * {kex:<45} - {pqc_options[kex]} [PQC DETECTED]")
            elif not quiet:
                print(f"    {kex}")
                
        if not quiet:
            print("-" * 60)
            if pqc_found:
                print(f"[+] SUCCESS: {host} supports Post-Quantum Cryptography (PQC) Key Exchange!")
                print(f"    Detected PQC algorithm(s): {', '.join(pqc_found)}")
            else:
                print(f"[-] WARNING: No post-quantum key exchange algorithms were advertised by {host}.")
                print("    The server only supports classical key exchange algorithms.")
        else:
            # Handle Quiet / Ultra-quiet output
            if pqc_found:
                if not fail_only:
                    print(f"{host}:{port} - SUPPORTED (Algorithms: {', '.join(pqc_found)})")
            else:
                print(f"{host}:{port} - UNSUPPORTED")
            
    except Exception as e:
        if not quiet:
            print(f"[-] Error parsing SSH KEX exchange: {e}")
        elif not fail_only:
            print(f"{host}:{port} - ERROR ({e})")
    finally:
        sock.close()

if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python3 check_ssh_pqc.py [flags] <host1> [host2]... [port]")
        print("Flags:")
        print("  -q    Quiet mode: Only prints the hostname and PQC support status.")
        print("  -qq   Ultra-quiet mode: Only prints hostnames that fail the PQC check.")
        sys.exit(1)
    
    # Parse arguments
    hosts = []
    port = 22
    quiet = False
    fail_only = False
    
    remaining_args = []
    for arg in sys.argv[1:]:
        if arg == '-q':
            quiet = True
        elif arg == '-qq':
            quiet = True
            fail_only = True
        else:
            remaining_args.append(arg)
            
    for arg in remaining_args:
        if arg.isdigit():
            port = int(arg)
        else:
            hosts.append(arg)
            
    if not hosts:
        print("[-] Error: No hostnames or IP addresses specified.")
        sys.exit(1)
        
    for host in hosts:
        check_ssh_pqc(host, port, quiet=quiet, fail_only=fail_only)
