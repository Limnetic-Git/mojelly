#!/usr/bin/env python3
# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).

import struct

from e2e_common import Reader, Suite, connect, get, request


HANDSHAKE = (
    b"GET /ws?room=1 HTTP/1.1\r\nHost: localhost\r\n"
    b"Connection: keep-alive, Upgrade\r\nUpgrade: websocket\r\n"
    b"Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
    b"Sec-WebSocket-Version: 13\r\n\r\n"
)


def frame(opcode, payload=b"", final=True):
    mask = b"\x01\x02\x03\x04"
    size = len(payload)
    head = bytes([opcode | (128 if final else 0)])
    if size < 126:
        head += bytes([128 | size])
    elif size < 65536:
        head += b"\xfe" + struct.pack("!H", size)
    else:
        head += b"\xff" + struct.pack("!Q", size)
    return head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(payload))


class WebSocketReader(Reader):
    def take(self, n):
        while len(self.buf) < n:
            self._fill()
        data, self.buf = self.buf[:n], self.buf[n:]
        return data

    def frame(self):
        opcode, size = self.take(2)
        if size & 128 or opcode & 0xF0 != 128:
            raise ValueError("Некорректный заголовок кадра сервера")
        if size == 126:
            size = int.from_bytes(self.take(2), "big")
        elif size == 127:
            size = int.from_bytes(self.take(8), "big")
        return opcode & 15, self.take(size)


def main():
    with Suite("WebSocket / Mojolt", {"MOJELLY_THREADS": "2", "MOJELLY_MAX_BODY": "1048576"}) as s:
        with connect() as sock:
            reader = WebSocketReader(sock)
            sock.sendall(HANDSHAKE[:45])
            sock.sendall(HANDSHAKE[45:] + frame(1, "Привет 🍇".encode()))
            response = reader.read_response()
            s.check("Переключение протокола", response.status == 101, response.status)
            s.check("Ключ ответа", response.header("Sec-WebSocket-Accept") ==
                    "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
            s.check("Первый кадр вместе с заголовками", reader.frame() == (1, "Привет 🍇".encode()))
            sock.sendall(frame(1, b"\xf0", False) + frame(9, b"ping") + frame(0, b"\x9f\x8d\x87"))
            s.check("Pong между фрагментами", reader.frame() == (10, b"ping"))
            s.check("Многобайтный символ в двух кадрах", reader.frame() == (1, "🍇".encode()))
            data = bytes(range(256)) * 4096
            wire = frame(2, data)
            sock.sendall(wire[:5])
            sock.sendall(wire[5:])
            s.check("Двоичное сообщение на границе лимита", reader.frame() == (2, data))
            s.check("Параллельный запрос HTTP", get("/").status == 200)
            sock.sendall(frame(1) + frame(2, b"\0\xff") + frame(8, b"\x03\xe8"))
            s.check("Пустое сообщение", reader.frame() == (1, b""))
            s.check("Сообщение перед закрытием", reader.frame() == (2, b"\0\xff"))
            s.check("Ответ на закрытие", reader.frame() == (8, b"\x03\xe8"))
            s.check("Закрытие сокета", reader.closed_by_peer())

        with connect() as first, connect() as second:
            a, b = WebSocketReader(first), WebSocketReader(second)
            first.sendall(b"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n" + HANDSHAKE)
            s.check("Переключение после HTTP", a.read_response().status == 200 and
                    a.read_response().status == 101)
            first.sendall(frame(2, b"one", False))
            second.sendall(HANDSHAKE + frame(1, b"two"))
            s.check("Второе соединение", b.read_response().status == 101 and
                    b.frame() == (1, b"two"))
            first.sendall(frame(0, b"!"))
            s.check("Независимые фрагменты", a.frame() == (2, b"one!"))

        for name, wire, code in [
            ("Без маски", b"\x81\x01a", 1002),
            ("Неверная кодировка", frame(1, b"\xff"), 1007),
            ("Превышение лимита", b"\x82\xff" + struct.pack("!Q", 1048577) + b"mask", 1009),
        ]:
            with connect() as sock:
                reader = WebSocketReader(sock)
                sock.sendall(HANDSHAKE + wire)
                reader.read_response()
                opcode, payload = reader.frame()
                s.check(name, opcode == 8 and int.from_bytes(payload[:2], "big") == code, payload)

        for name, raw, expected in [
            ("Неизвестный путь", HANDSHAKE.replace(b"/ws", b"/json"), 404),
            ("Неверный ключ", HANDSHAKE.replace(b"dGhl", b"???"), 400),
            ("Неверная версия", HANDSHAKE.replace(b": 13", b": 12"), 400),
            ("Запрос с телом", HANDSHAKE[:-2] + b"Content-Length: 1\r\n\r\nx", 400),
        ]:
            s.check(name, request(raw).status == expected)
        s.check("Обычный GET не открывает WebSocket", get("/ws").status == 404)
        s.finish()


if __name__ == "__main__":
    main()
