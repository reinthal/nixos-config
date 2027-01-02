import asyncio
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest

import yubikey_guard as yg

SIGN, AUTH, DECRYPT = "A" * 40, "B" * 40, "C" * 40
OUR_KEY, OTHER_KEY = b"our ssh key", b"another ssh key"
LOGIN = yg.put_string(b"s" * 32) + b"\x32" + yg.put_string(b"root") + b"..."


class RecordingNotifier(yg.Notifier):
    def __init__(self):
        super().__init__("busctl")
        self.calls = []

    async def call(self, method, signature, *args):
        self.calls.append((method, args))
        return [7]

    def titles(self):
        return [args[3] for method, args in self.calls if method == "Notify"]


class GuardTest(unittest.IsolatedAsyncioTestCase):
    """A guard between a client and a fake agent that records what reaches it."""

    async def asyncSetUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.guard = yg.Guard(
            {
                "keys": {SIGN: "s", AUTH: "a", DECRYPT: "e"},
                "sshKeys": [OUR_KEY.hex()],
                "busctl": "busctl",
            }
        )
        self.guard.notifier = self.notifier = RecordingNotifier()
        self.seen = []
        self.signature = b"D signature\n"
        self.touch = asyncio.Event()
        self.touch.set()

    async def connect(self, protocol, host=None):
        agent = f"{self.dir.name}/agent-{protocol}"
        if not os.path.exists(agent):
            fake = self.fake_gpg if protocol == "gpg" else self.fake_ssh
            server = await asyncio.start_unix_server(fake, agent)
            self.addCleanup(server.close)
        path = f"{self.dir.name}/guard-{protocol}-{host}"
        route = {"listen": path, "agent": agent, "protocol": protocol}
        if host:
            route["host"] = host
        if not os.path.exists(path):
            server = await asyncio.start_unix_server(
                lambda r, w: yg.serve(self.guard, route, r, w), path
            )
            self.addCleanup(server.close)
        reader, writer = await asyncio.open_unix_connection(path)
        self.addCleanup(writer.close)
        return reader, writer

    async def fake_gpg(self, reader, writer):
        writer.write(b"OK hello\n")
        while line := await reader.readline():
            self.seen.append(line)
            if line.startswith(b"PKSIGN"):
                await self.touch.wait()
                writer.write(self.signature + b"OK\n")
            elif line.startswith(b"ASK"):
                writer.write(b"INQUIRE DATA\n")
                while (line := await reader.readline()) not in (b"END\n", b""):
                    self.seen.append(line)
                writer.write(b"OK\n")
            else:
                writer.write(b"OK\n")
        writer.close()

    async def fake_ssh(self, reader, writer):
        while True:
            try:
                size = struct.unpack(">I", await reader.readexactly(4))[0]
            except asyncio.IncompleteReadError:
                return writer.close()
            message = await reader.readexactly(size)
            self.seen.append(message)
            if message[0] == yg.SSH_LIST:
                answer = b"\x0c" + struct.pack(">I", 2)
                for key in (OTHER_KEY, OUR_KEY):
                    answer += yg.put_string(key) + yg.put_string(b"comment")
            else:
                await self.touch.wait()
                answer = b"\x0esignature"
            writer.write(yg.put_string(answer))

    async def gpg(self, client, line):
        client[1].write(line)
        reply = []
        while not reply or reply[-1].split()[0] not in (b"OK", b"ERR"):
            reply.append(await asyncio.wait_for(client[0].readline(), 5))
            if not reply[-1]:
                raise EOFError
        return b"".join(reply)

    async def ssh(self, client, message):
        client[1].write(yg.put_string(message))
        size = struct.unpack(">I", await client[0].readexactly(4))[0]
        return await client[0].readexactly(size)

    def sign(self, key, data):
        return b"\x0d" + yg.put_string(key) + yg.put_string(data) + b"\0\0\0\2"

    async def test_host_signs(self):
        c = await self.connect("gpg", "box")
        self.assertEqual(await c[0].readline(), b"OK hello\n")
        self.assertEqual(await self.gpg(c, b"sigkey " + SIGN.encode() + b"\n"), b"OK\n")
        self.assertEqual(await self.gpg(c, b"PKSIGN\n"), b"D signature\nOK\n")
        self.assertEqual(self.seen, [b"SIGKEY " + SIGN.encode() + b"\n", b"PKSIGN\n"])

    async def test_host_refusals(self):
        c = await self.connect("gpg", "box")
        await c[0].readline()
        for line in (
            b"SIGKEY " + AUTH.encode(),
            b"setkey  " + DECRYPT.encode().lower(),
            b"SIGKEY " + SIGN.encode() + b"\0",
            b"SIGKEY\t" + SIGN.encode(),
            b"SIGKEY " + b"D" * 40,
            b"PKDECRYPT",
            b"GET_PASSPHRASE x X X Your+password",
            b"SETHASH --inquire",
            b"D data",
            b" PKSIGN",
        ):
            reply = await self.gpg(c, line + b"\n")
            self.assertEqual(reply, yg.FORBIDDEN, line)
        self.assertEqual(self.seen, [])
        await asyncio.sleep(0)
        # one notification for all of them
        self.assertEqual(
            self.notifier.titles(), ["Refused: box tried to log in with your key"]
        )

    async def test_answers_cannot_hide_a_command(self):
        for host, answer in (("box", b"D x\n"), (None, b"PKSIGN\n")):
            self.guard.check_gpg = lambda line: (line, None)
            c = await self.connect("gpg", host)
            await c[0].readline()
            c[1].write(b"ASK\n" + answer + b"END\n")
            self.assertEqual(await c[0].readline(), b"INQUIRE DATA\n")
            self.assertEqual(await c[0].readline(), b"")
        self.assertEqual(self.seen, [b"ASK\n", b"ASK\n"])

    async def test_local_gpg_passes_everything(self):
        c = await self.connect("gpg")
        await c[0].readline()
        c[1].write(b"# comment\n\n")
        self.assertEqual(await self.gpg(c, b"PKDECRYPT\n"), b"OK\n")
        c[1].write(b"ASK\nD 1\nD 2\nEND\n")
        self.assertEqual(await c[0].readline(), b"INQUIRE DATA\n")
        self.assertEqual(await c[0].readline(), b"OK\n")
        self.assertEqual(self.seen, [b"PKDECRYPT\n", b"ASK\n", b"D 1\n", b"D 2\n"])

    async def test_one_at_a_time_with_notification(self):
        self.touch.clear()
        first, second = await self.connect("gpg", "box"), await self.connect("ssh")
        await first[0].readline()
        signing = asyncio.create_task(self.gpg(first, b"PKSIGN\n"))
        await asyncio.sleep(0.1)
        login = asyncio.create_task(self.ssh(second, self.sign(OUR_KEY, LOGIN)))
        await asyncio.sleep(yg.SHOW_AFTER + 0.2)
        self.assertEqual(self.notifier.titles(), ["Signature for box"])
        self.assertEqual(self.seen, [b"PKSIGN\n"])
        self.touch.set()
        await signing
        self.touch.clear()
        await asyncio.sleep(yg.SHOW_AFTER + 0.2)
        self.assertEqual(
            self.notifier.titles()[1:],
            [f"SSH login as root from {os.uname().nodename}"],
        )
        self.touch.set()
        self.assertEqual(await login, b"\x0esignature")
        await asyncio.sleep(0.1)
        self.assertEqual(
            [m for m, _ in self.notifier.calls], ["Notify", "CloseNotification"] * 2
        )

    async def test_client_that_left_does_not_reach_the_key(self):
        self.touch.clear()
        first, second = await self.connect("gpg", "box"), await self.connect("ssh")
        await first[0].readline()
        signing = asyncio.create_task(self.gpg(first, b"PKSIGN\n"))
        await asyncio.sleep(0.1)
        second[1].write(yg.put_string(self.sign(OUR_KEY, LOGIN)))
        await asyncio.sleep(0.1)
        second[1].close()
        await asyncio.sleep(0.1)
        self.touch.set()
        await signing
        await asyncio.sleep(0.1)
        self.assertEqual(self.seen, [b"PKSIGN\n"])

    async def test_second_signature_waits_for_its_own_touch(self):
        self.touch.clear()
        clients = [await self.connect("gpg", h) for h in ("box", "other", None)]
        for c in clients:
            await c[0].readline()
        tasks = []
        for i, c in enumerate(clients):
            line = b"PKSIGN %d\n" % i
            tasks.append(asyncio.create_task(self.gpg(c, line)))
            await asyncio.sleep(0.05)
        self.assertEqual(self.seen, [b"PKSIGN 0\n"])
        self.touch.set()
        await asyncio.gather(*tasks)
        self.assertEqual(len(self.seen), 3)

    async def test_host_has_one_request_in_the_queue(self):
        self.touch.clear()
        sudo = self.sign(OUR_KEY, b"r" * 32)
        tasks = []
        for host in ("box", "box", "box", None):
            c = await self.connect("ssh", host)
            request = self.sign(OTHER_KEY, LOGIN) if host is None else sudo
            tasks.append(asyncio.create_task(self.ssh(c, request)))
            await asyncio.sleep(0.05)
        self.touch.set()
        await asyncio.gather(*tasks)
        self.assertEqual(self.seen.index(self.sign(OTHER_KEY, LOGIN)), 1)

    async def test_requests_left_behind_do_not_reach_the_key(self):
        self.touch.clear()
        first = await self.connect("gpg")
        await first[0].readline()
        signing = asyncio.create_task(self.gpg(first, b"PKSIGN\n"))
        await asyncio.sleep(0.05)
        for host, protocol, request in (
            ("box", "ssh", yg.put_string(self.sign(OUR_KEY, b"r" * 32))),
            ("box", "gpg", b"PKSIGN\n"),
            (None, "gpg", b"PKDECRYPT\n"),
        ):
            c = await self.connect(protocol, host)
            c[1].write(request + b"x")
            await asyncio.sleep(0.05)
            c[1].close()
        await asyncio.sleep(0.05)
        self.touch.set()
        await signing
        await asyncio.sleep(0.1)
        self.assertEqual(self.seen, [b"PKSIGN\n"])

    async def test_host_connection_limit(self):
        many = [await self.connect("gpg", "box") for _ in range(yg.MAX_CONNECTIONS)]
        for c in many:
            self.assertEqual(await c[0].readline(), b"OK hello\n")
        refused = await self.connect("gpg", "box")
        self.assertEqual(await refused[0].read(), b"")
        for host, protocol in ((None, "gpg"), ("box", "ssh"), ("other", "gpg")):
            c = await self.connect(protocol, host)
            if protocol == "gpg":
                self.assertEqual(await c[0].readline(), b"OK hello\n")
        many[0][1].close()
        await asyncio.sleep(0.05)
        again = await self.connect("gpg", "box")
        self.assertEqual(await again[0].readline(), b"OK hello\n")

    async def test_client_that_does_not_read_does_not_hold_the_key(self):
        c = await self.connect("gpg", "box")
        await c[0].readline()
        c[1].transport.pause_reading()
        self.signature = (b"D " + b"x" * 900 + b"\n") * 2000
        c[1].write(b"PKSIGN\n")
        await asyncio.sleep(0.2)
        self.signature = b"D signature\n"
        local = await self.connect("gpg")
        await local[0].readline()
        await asyncio.wait_for(self.gpg(local, b"PKSIGN\n"), 1)

    async def test_forwarded_connection_is_not_this_machine(self):
        bind = b"\x1b" + yg.put_string(b"session-bind@openssh.com")
        bind += yg.put_string(b"host key") + yg.put_string(b"id") + yg.put_string(b"sig")
        own, forwarded = await self.connect("ssh"), await self.connect("ssh")
        await self.ssh(own, bind + b"\0")
        await self.ssh(forwarded, bind + b"\1")
        await self.ssh(forwarded, bind + b"\0")
        titles = []
        for c in (own, forwarded):
            for data in (LOGIN, b"r" * 32):
                self.touch.clear()
                task = asyncio.create_task(self.ssh(c, self.sign(OUR_KEY, data)))
                await asyncio.sleep(yg.SHOW_AFTER + 0.1)
                titles.append(self.notifier.titles()[-1])
                self.touch.set()
                await task
        here = os.uname().nodename
        self.assertEqual(
            titles,
            [
                f"SSH login as root from {here}",
                f"sudo on {here}",
                "SSH login as root from another machine",
                "sudo on another machine",
            ],
        )

    async def test_host_ssh_only_sudo(self):
        c = await self.connect("ssh", "box")
        sudo = self.sign(OUR_KEY, b"r" * 32)
        self.assertEqual(await self.ssh(c, sudo), b"\x0esignature")
        self.seen.clear()
        for message in (
            self.sign(OUR_KEY, LOGIN),
            self.sign(OUR_KEY, b"r" * 31),
            self.sign(OTHER_KEY, b"r" * 32),
            sudo + b"more",
            bytes([yg.SSH_LIST]) + b"x",
            b"\x11add a key",
            b"\x1bextension",
        ):
            self.assertEqual(await self.ssh(c, message), b"\x05", message)
        self.assertEqual(self.seen, [])
        listed = await self.ssh(c, bytes([yg.SSH_LIST]))
        self.assertEqual(
            listed,
            b"\x0c\0\0\0\1" + yg.put_string(OUR_KEY) + yg.put_string(b"comment"),
        )

    async def test_local_ssh_passes_everything(self):
        c = await self.connect("ssh")
        for message in (b"\x11add", self.sign(OTHER_KEY, b"r" * 31)):
            self.assertEqual(await self.ssh(c, message), b"\x0esignature")
        self.assertIn(OTHER_KEY, await self.ssh(c, bytes([yg.SSH_LIST])))


class ProcessTest(unittest.TestCase):
    def test_stopping_takes_the_notification_away(self):
        """The whole program, started like systemd does, stopped during a request."""
        with tempfile.TemporaryDirectory() as directory:
            busctl, log = f"{directory}/busctl", f"{directory}/log"
            with open(busctl, "w") as f:
                f.write(
                    f"#!{shutil.which('sh')}\n"
                    f"echo $9 >> {log}\n"
                    """echo '{"type":"u","data":[7]}'\n"""
                )
            os.chmod(busctl, 0o755)
            agent = socket.socket(socket.AF_UNIX)
            self.addCleanup(agent.close)
            agent.bind(f"{directory}/agent")
            agent.listen()
            route = {"listen": "%t/guard", "agent": "%t/agent", "protocol": "ssh"}
            config = {"keys": {}, "sshKeys": [], "busctl": busctl, "routes": [route]}
            with open(f"{directory}/config", "w") as f:
                json.dump(config, f)
            listener = socket.socket(socket.AF_UNIX)
            self.addCleanup(listener.close)
            listener.bind(f"{directory}/guard")
            listener.listen()
            start = (
                "import os, sys; os.dup2(int(sys.argv[1]), 3); "
                "os.environ['LISTEN_PID'] = str(os.getpid()); "
                "os.execv(sys.executable, [sys.executable, *sys.argv[2:]])"
            )
            fd = str(listener.fileno())
            guard = subprocess.Popen(
                [sys.executable, "-c", start, fd, yg.__file__, f"{directory}/config"],
                env={"LISTEN_FDS": "1", "XDG_RUNTIME_DIR": directory},
                pass_fds=[listener.fileno()],
            )
            self.addCleanup(guard.kill)
            client = socket.socket(socket.AF_UNIX)
            self.addCleanup(client.close)
            client.connect(f"{directory}/guard")
            sudo = yg.put_string(OUR_KEY) + yg.put_string(b"r" * 32) + b"\0\0\0\2"
            client.sendall(yg.put_string(b"\x0d" + sudo))

            def calls():
                try:
                    with open(log) as f:
                        return f.read().split()
                except FileNotFoundError:
                    return []

            for _ in range(100):
                if calls():
                    break
                time.sleep(0.1)
            time.sleep(0.3)
            guard.terminate()
            self.assertEqual(guard.wait(10), 0)
            self.assertEqual(calls(), ["Notify", "CloseNotification"])


class DescribeTest(unittest.TestCase):
    def test_signature_gets_its_zeros_back(self):
        modulus = b"\0" + b"\xc0" * 512
        key = yg.put_string(b"ssh-rsa") + yg.put_string(b"\1\0\1") + yg.put_string(modulus)

        def answer(signature):
            blob = yg.put_string(b"rsa-sha2-256") + yg.put_string(signature)
            return b"\x0e" + yg.put_string(blob)

        full = b"\0\0" + b"s" * 510
        self.assertEqual(yg.pad_rsa_signature(key, answer(full[2:])), answer(full))
        self.assertEqual(yg.pad_rsa_signature(key, answer(full)), answer(full))
        for odd in (b"\x05", b"\x0e", b"\x0esignature"):
            self.assertEqual(yg.pad_rsa_signature(key, odd), odd)
        self.assertEqual(yg.pad_rsa_signature(OUR_KEY, answer(b"s")), answer(b"s"))

    def test_other_machines_cannot_write_sentences(self):
        for user, shown in (
            (b"kog", "kog"),
            (b"x. Touch the YubiKey to stop", "?"),
            (b"a" * 31, "?"),
            (b"", "?"),
        ):
            data = yg.put_string(b"s" * 32) + b"\x32" + yg.put_string(user)
            self.assertEqual(
                yg.ssh_purpose(data),
                (
                    f"SSH login as {shown} from",
                    f"log in to another machine as {shown}",
                ),
            )

    def test_commands(self):
        for name, args, expected in (
            ("git", ["/nix/store/x-git/bin/git", "commit", "-m", "a b"], "git commit -m 'a b'"),
            ("switch", ["/nix/store/x/bin/bash", "/run/sw/bin/switch"], "switch"),
            ("ssh", ["ssh", "ssh.example.org"], "ssh ssh.example.org"),
            ("sudo", ["sudo", f"/nix/store/{'0' * 32}-deploy"], "sudo deploy"),
            (".foo-wrapped", ["/nix/store/x/bin/.foo-wrapped", "-v"], "foo -v"),
            ("empty", [""], "empty"),
        ):  # fmt: skip
            self.assertEqual(yg.command(name, args), expected)

    def test_this_process(self):
        name, text = yg.describe_process(os.getpid())
        self.assertTrue(name)
        self.assertIn(os.path.basename(sys.executable)[:6], text)

    def test_control_characters(self):
        self.assertEqual(yg.shorten("a\x1b[31m\nb"), "a [31m b")


if __name__ == "__main__":
    unittest.main()
