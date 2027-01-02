"""Shows who is asking whenever the YubiKey waits for a touch.

Sits between gpg-agent and everything that uses it: programs on this machine and,
through SSH, other machines. Each request that uses a private key is announced in
a desktop notification with what it is for and where it comes from. Requests run
one at a time, so the touch always belongs to the notification on screen.

Other machines get one socket each, which is how their name is known. They can
only do two things there: sign with the signing key (commits, files) and answer
the challenge that sudo sends (pam_rssh, 32 random bytes). Anything else, such as
logging in to a third machine or decrypting, is refused and announced. A machine
reached with `ssh -A` uses this machine's own socket: it may ask for anything that
the SSH key can do, and the notification says that it isn't this machine asking.

Started by systemd with the listening sockets, see home-manager/gpg/guard.nix.
"""

import asyncio
import collections
import contextlib
import html
import json
import os
import pwd
import re
import select
import shlex
import signal
import socket
import struct
import sys
import time

MAX_LINE = 1002  # libassuan's limit, line feed included
MAX_SSH_MESSAGE = 256 * 1024
MAX_CONNECTIONS = 8  # per socket of another machine, so that it can't use up ours
ANSWER_TIMEOUT = 10  # for another machine to answer a question from gpg-agent
KEY_TIMEOUT = 300  # for a request that uses a key, typing the PIN included
SHOW_AFTER = 0.3  # seconds; keys without a touch are done before this

# What gpg on another machine needs for a signature. gpg-agent's own restricted
# mode also allows password prompts with any text, and the other private keys.
REMOTE_COMMANDS = {
    "AGENT_ID", "BYE", "GETINFO", "HAVEKEY", "KEYINFO", "NOP", "OPTION", "PKSIGN",
    "READKEY", "RESET", "SCD", "SETHASH", "SETKEY", "SETKEYDESC", "SIGKEY",
}  # fmt: skip
FORBIDDEN = b"ERR 67109115 Forbidden <GPG Agent>\n"

SSH_FAILURE, SSH_LIST, SSH_IDENTITIES, SSH_SIGN, SSH_SIGNATURE = 5, 11, 12, 13, 14
SSH_EXTENSION = 27
SUDO_CHALLENGE = 32  # bytes; an SSH login is always longer

IS_IT_YOU = "Touch the YubiKey if that's you."

SHELLS = {"bash", "dash", "fish", "nu", "sh", "zsh"}


class Closed(Exception):
    """One side went away or broke the protocol: drop the connection."""


# --- The program that is asking, for requests from this machine


def read_process(pid):
    """(name, command line, parent, session) of a process, or None."""
    try:
        with open(f"/proc/{pid}/stat", "rb") as f:
            stat = f.read().decode(errors="replace")
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            args = f.read().decode(errors="replace").rstrip("\0").split("\0")
    except OSError:
        return None
    name = stat[stat.index("(") + 1 : stat.rindex(")")]
    fields = stat[stat.rindex(")") + 2 :].split()
    return name, args, int(fields[1]), int(fields[3])


def command(name, args):
    """The command as it was typed: no store paths, no interpreter of a script."""
    interpreted = not os.path.basename(args[0]).startswith(name)
    if interpreted and len(args) > 1 and os.path.basename(args[1]).startswith(name):
        args = args[1:]
    program = re.sub(r"^\.(.+)-wrapped$", r"\1", os.path.basename(args[0]))
    args = [re.sub("/nix/store/[0-9a-z]{32}-", "", arg) for arg in args[1:]]
    return shlex.join([program or name, *args])


def shorten(text, limit=120):
    text = "".join(c if c.isprintable() else " " for c in text)
    return text if len(text) <= limit else text[: limit - 1] + "…"


def describe_process(pid):
    """Which command asks, who started it and where. Also its bare name."""
    chain = []
    session = None
    directory = None
    while pid > 1 and len(chain) < 8:
        process = read_process(pid)
        if process is None:
            break
        name, args, parent, process_session = process
        session = session or process_session
        if process_session != session or name in SHELLS:
            break
        chain.append((name, command(name, args)))
        if directory is None:
            try:
                directory = os.readlink(f"/proc/{pid}/cwd")
            except OSError:
                pass  # sudo runs as root: take it from what started sudo
        pid = parent
    if not chain:
        return "", "An unknown program"
    if directory is None and pid > 1:
        try:
            directory = os.readlink(f"/proc/{pid}/cwd")
        except OSError:
            pass
    # "git commit" says more than the gpg command it runs.
    if len(chain) > 1 and chain[0][0].startswith("gpg"):
        chain = chain[1:]
    text = shorten(chain[0][1])
    if len(chain) > 1:
        text += "\nstarted by " + shorten(chain[-1][1])
    if directory:
        home = pwd.getpwuid(os.getuid()).pw_dir
        if directory == home or directory.startswith(home + "/"):
            directory = "~" + directory[len(home) :]
        text += "\nin " + shorten(directory)
    return chain[0][0], text


# --- Notifications


class Notifier:
    def __init__(self, busctl):
        self.busctl = busctl
        self.refused = {}
        self.tasks = set()

    def background(self, work):
        task = asyncio.create_task(work)
        self.tasks.add(task)
        task.add_done_callback(self.tasks.discard)

    async def call(self, method, signature, *args):
        bus = "org.freedesktop.Notifications"
        process = None
        try:
            process = await asyncio.create_subprocess_exec(
                self.busctl, "--user", "--json=short", "--timeout=5", "--", "call",
                bus, "/org/freedesktop/Notifications", bus, method, signature, *args,
                stdout=asyncio.subprocess.PIPE,
            )  # fmt: skip
            out, _ = await asyncio.wait_for(process.communicate(), 10)
            return json.loads(out)["data"] if out else None
        except (OSError, ValueError, KeyError, TimeoutError) as e:
            if process and process.returncode is None:
                process.kill()
            print(f"could not reach the notification service: {e!r}", flush=True)

    async def notify(self, title, text, urgency, expire_ms):
        # The body may hold markup, and programs choose their own command line.
        reply = await self.call(
            "Notify", "susssasa{sv}i", "YubiKey", "0", "dialog-password",
            title, html.escape(text, quote=False),
            "0", "1", "urgency", "y", str(urgency), str(expire_ms),
        )  # fmt: skip
        return reply[0] if reply else None

    async def show_while(self, done, title, text):
        try:
            await asyncio.wait_for(done.wait(), SHOW_AFTER)
            return
        except TimeoutError:
            pass
        # 0: until closed. Wayle takes anything else down after five seconds.
        shown = await self.notify(title, text, 2, 0)
        try:
            await done.wait()
        finally:  # also when this program is told to stop
            if shown is not None:
                await self.call("CloseNotification", "u", str(shown))

    def refuse(self, host, what):
        title = f"Refused: {host} tried to {what}"
        print(title, flush=True)
        # ssh and gpg try again by themselves. Once per half minute is enough.
        now = time.monotonic()
        if now - self.refused.get(host, -30) >= 30:
            self.refused[host] = now
            text = "It may only sign and use sudo."
            self.background(self.notify(title, text, 1, 10_000))


# --- Requests


class Guard:
    def __init__(self, config):
        self.keys = config["keys"]
        self.ssh_keys = [bytes.fromhex(k) for k in config["sshKeys"]]
        self.notifier = Notifier(config["busctl"])
        self.key_in_use = asyncio.Lock()
        self.connections = collections.Counter()
        self.host_turn = collections.defaultdict(asyncio.Lock)
        self.this_host = socket.gethostname()

    async def use_key(self, host, client, title, details, advice, work):
        """Runs one request that uses a private key, with its notification.

        Nothing may reach the key except through `work`, or the touch could go to a
        request other than the one on screen.
        """
        text = f"{details}\n{advice}".strip()
        # Another machine waits for its own turn first, so that it never has more
        # than one request in front of the others.
        turn = self.host_turn[host] if host else contextlib.nullcontext()
        async with turn, self.key_in_use:
            if has_left(client):  # gave up while another request was waiting
                raise Closed("client left")
            done = asyncio.Event()
            self.notifier.background(self.notifier.show_while(done, title, text))
            start = time.monotonic()
            result = "failed"
            try:
                async with asyncio.timeout(KEY_TIMEOUT):
                    ok, reply = await work()
                result = "done" if ok else "refused by the key or not touched in time"
                return reply
            finally:
                done.set()
                seconds = time.monotonic() - start
                who = details.replace("\n", ", ")
                print(f"{title}: {result} after {seconds:.1f} s. {who}", flush=True)

    # gpg

    async def serve_gpg(self, host, client, agent, pid):
        client_in, client_out = client
        agent_in, agent_out = agent

        async def read_line(stream, timeout=None):
            line = await asyncio.wait_for(stream.readline(), timeout)
            if not line.endswith(b"\n") or len(line) > MAX_LINE:
                raise Closed("end of connection or line too long")
            return line

        async def ask(command=None):
            """Passes on a command and its reply. True if that is OK, and nothing."""
            if command:
                agent_out.write(command)
                await agent_out.drain()
            while True:
                line = await read_line(agent_in)
                # Don't wait for the client to read it. The key may be waiting for a
                # touch, also when the client is gone or stopped reading.
                client_out.write(line)
                word = line.split()[0] if line.strip() else b""
                if word in (b"OK", b"ERR"):
                    return word == b"OK", None
                while word == b"INQUIRE":
                    answer = await read_line(client_in, ANSWER_TIMEOUT if host else None)
                    last = answer.split()[:1] in ([b"END"], [b"CAN"])
                    # Anything else would reach gpg-agent as a new command,
                    # unseen. Other machines are never asked for data here.
                    if not last and (host or not answer.startswith((b"D ", b"#"))):
                        raise Closed("unexpected answer")
                    agent_out.write(answer)
                    await agent_out.drain()
                    if last:
                        break

        await ask()  # the agent's greeting
        while True:
            await client_out.drain()
            line = await read_line(client_in)
            if line.strip() == b"" or line.startswith(b"#"):
                continue
            name = line.split()[0].decode(errors="replace").upper()
            if host:
                line, refusal = self.check_gpg(line)
                if refusal:
                    self.notifier.refuse(host, refusal)
                if line is None:
                    client_out.write(FORBIDDEN)
                    continue
            if name not in ("PKSIGN", "PKDECRYPT"):
                await ask(line)
                if name == "BYE":
                    return
                continue
            if host:
                title = f"Signature for {host}"
                details = ""
                advice = "Touch the YubiKey only if you are signing a commit or file there."
            else:
                title = "Signature" if name == "PKSIGN" else "Decryption"
                title += f" on {self.this_host}"
                details = describe_process(pid)[1]
                advice = IS_IT_YOU

            async def use(line=line):
                return await ask(line)

            await self.use_key(host, client_out, title, details, advice, use)

    def check_gpg(self, line):
        """(line to pass on or None, what to announce as refused or None)."""
        match = re.fullmatch(rb"([A-Za-z_]+)(?: +([ -~]*))?\n", line)
        if not match:
            return None, None
        name = match[1].decode().upper()
        rest = (match[2] or b"").decode()
        if name in ("SIGKEY", "SETKEY"):
            usage = self.keys.get(rest.strip().upper())
            if usage != "s":
                other = {"a": "log in with", "e": "decrypt with"}.get(usage, "use")
                return None, f"{other} your key"
        elif name == "SETHASH" and "--inquire" in rest:
            return None, None
        elif name not in REMOTE_COMMANDS:
            return None, None
        return f"{name} {rest}".rstrip().encode() + b"\n", None

    # ssh

    async def serve_ssh(self, host, client, agent, pid):
        client_in, client_out = client
        agent_in, agent_out = agent

        async def read_message(stream):
            (length,) = struct.unpack(">I", await stream.readexactly(4))
            if not 0 < length <= MAX_SSH_MESSAGE:
                raise Closed("bad message length")
            return await stream.readexactly(length)

        async def write_message(stream, message):
            stream.write(struct.pack(">I", len(message)) + message)
            await stream.drain()

        forwarded = False
        while True:
            message = await read_message(client_in)
            # Never back to False: what follows comes from the other machine.
            forwarded = forwarded or announces_forwarding(message)

            async def ask(message=message):
                await write_message(agent_out, message)
                answer = await read_message(agent_in)
                return answer[0] != SSH_FAILURE, answer

            if message[0] == SSH_SIGN:
                try:
                    key, rest = take_string(message[1:])
                    data, rest = take_string(rest)
                except ValueError:
                    raise Closed("bad sign request") from None
                allowed = key in self.ssh_keys and len(data) == SUDO_CHALLENGE
                if host and (not allowed or len(rest) != 4):
                    self.notifier.refuse(host, ssh_purpose(data)[1])
                    answer = bytes([SSH_FAILURE])
                else:
                    about = self.describe_ssh(host, data, pid, forwarded)
                    answer = await self.use_key(host, client_out, *about, ask)
                    answer = pad_rsa_signature(key, answer)
            elif not host:
                _, answer = await ask()
            elif message == bytes([SSH_LIST]):
                _, answer = await ask()
                answer = self.only_our_keys(answer)
            else:
                answer = bytes([SSH_FAILURE])
            await write_message(client_out, answer)

    def describe_ssh(self, host, data, pid, forwarded):
        if host:
            advice = "Touch the YubiKey only if you just ran sudo there."
            return f"sudo on {host}", "", advice
        purpose = ssh_purpose(data)[0]
        details = describe_process(pid)[1]
        if forwarded:
            advice = "Touch the YubiKey only if you just started that there."
            return f"{purpose} another machine", f"asked through {details}", advice
        return f"{purpose} {self.this_host}", details, IS_IT_YOU

    def only_our_keys(self, answer):
        """The list of keys without those that another machine can't use."""
        try:
            if answer[0] != SSH_IDENTITIES:
                raise ValueError
            (count,) = struct.unpack(">I", answer[1:5])
            rest = answer[5:]
            kept = []
            for _ in range(count):
                key, rest = take_string(rest)
                comment, rest = take_string(rest)
                if key in self.ssh_keys:
                    kept.append(put_string(key) + put_string(comment))
        except (ValueError, struct.error):
            return bytes([SSH_FAILURE])
        return struct.pack(">BI", SSH_IDENTITIES, len(kept)) + b"".join(kept)


def take_string(data):
    if len(data) < 4:
        raise ValueError("too short")
    end = 4 + struct.unpack(">I", data[:4])[0]
    if len(data) < end:
        raise ValueError("too short")
    return data[4:end], data[end:]


def put_string(data):
    return struct.pack(">I", len(data)) + data


def has_left(client):
    """Whether the client closed its end, also when it sent more before that."""
    if client.is_closing():
        return True
    poll = select.poll()
    poll.register(client.get_extra_info("socket"), select.POLLRDHUP)
    return bool(poll.poll(0))


def announces_forwarding(message):
    """Whether ssh says that the other end of this connection is another machine."""
    if message[0] != SSH_EXTENSION:
        return False
    try:
        name, rest = take_string(message[1:])
        for _ in ("host key", "session", "signature"):
            _, rest = take_string(rest)
    except ValueError:
        return False
    return name == b"session-bind@openssh.com" and rest != b"\0"


def pad_rsa_signature(key, answer):
    """The answer with the leading zeros that gpg-agent leaves out.

    One in 256 signatures starts with a zero byte. ssh accepts them either way, but
    pam_rssh (sudo) only takes the full length.
    """
    try:
        kind, rest = take_string(key)
        if kind != b"ssh-rsa" or answer[0] != SSH_SIGNATURE:
            return answer
        modulus = take_string(take_string(rest)[1])[0].lstrip(b"\0")
        algorithm, rest = take_string(take_string(answer[1:])[0])
        signature = take_string(rest)[0].rjust(len(modulus), b"\0")
    except ValueError:
        return answer
    blob = put_string(algorithm) + put_string(signature)
    return bytes([SSH_SIGNATURE]) + put_string(blob)


def ssh_purpose(data):
    """What the data is for: (start of a title, what a refused machine tried)."""

    def name(field):
        # Another machine may have chosen it, so don't show whole sentences.
        text = field.decode(errors="replace")
        return text if re.fullmatch(r"[\w.@-]{1,30}", text, re.ASCII) else "?"

    if len(data) == SUDO_CHALLENGE:
        return "sudo on", "use sudo with an unknown key"
    try:
        if data.startswith(b"SSHSIG"):
            namespace = name(take_string(data[6:])[0])
            return f"SSH signature ({namespace}) on", "sign with your SSH key"
        _, rest = take_string(data)
        if rest[:1] == b"\x32":  # SSH_MSG_USERAUTH_REQUEST
            user = name(take_string(rest[1:])[0])
            return f"SSH login as {user} from", f"log in to another machine as {user}"
    except ValueError:
        pass
    return "Unknown use of the SSH key on", "use your SSH key"


# --- Sockets


async def serve(guard, route, client_in, client_out):
    host = route.get("host")
    path = route["listen"]
    if host and guard.connections[path] >= MAX_CONNECTIONS:
        guard.notifier.refuse(host, "open too many connections")
        client_out.close()
        return
    guard.connections[path] += 1
    agent_out = None
    try:
        peer = client_out.get_extra_info("socket")
        credentials = peer.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
        pid = struct.unpack("3i", credentials)[0]
        agent = await asyncio.open_unix_connection(route["agent"])
        agent_out = agent[1]
        serve_protocol = {"gpg": guard.serve_gpg, "ssh": guard.serve_ssh}
        client = client_in, client_out
        await serve_protocol[route["protocol"]](host, client, agent, pid)
    except (Closed, OSError, EOFError, TimeoutError, ValueError) as e:
        if not isinstance(e, (Closed, EOFError, ConnectionError)):
            print(f"{path}: {e!r}", flush=True)
    finally:
        guard.connections[path] -= 1
        for stream in (client_out, agent_out):
            if stream:
                stream.close()


async def main():
    runtime = os.environ["XDG_RUNTIME_DIR"]
    with open(sys.argv[1]) as f:
        config = json.load(f)
    routes = {}
    for route in config["routes"]:
        route = {k: v.replace("%t", runtime) for k, v in route.items()}
        routes[route["listen"]] = route

    if os.environ.get("LISTEN_PID") != str(os.getpid()):
        sys.exit("must be started by systemd, with its sockets")
    guard = Guard(config)
    servers = []
    for fd in range(3, 3 + int(os.environ["LISTEN_FDS"])):
        listener = socket.socket(fileno=fd)
        route = routes[listener.getsockname()]

        def handler(client_in, client_out, route=route):
            return serve(guard, route, client_in, client_out)

        # systemd owns the socket files, so don't remove them on the way out.
        servers.append(
            await asyncio.start_unix_server(handler, sock=listener, cleanup_socket=False)
        )
    this = asyncio.current_task()
    asyncio.get_running_loop().add_signal_handler(signal.SIGTERM, this.cancel)
    await asyncio.gather(*(server.serve_forever() for server in servers))


if __name__ == "__main__":
    with contextlib.suppress(asyncio.CancelledError):
        asyncio.run(main())
