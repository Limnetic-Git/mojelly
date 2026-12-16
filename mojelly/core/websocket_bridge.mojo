# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).

from std.memory import OwnedPointer, Pointer
from mojelly.core.router_handlers import RouterHandlers
from mojelly.websocket import WebSocketHandler, WebSocketMessage
from mojolt.websockets.aliases import Bytes
from mojolt.websockets.frames import OpCode
from mojolt.websockets.http import HTTPRequest
from mojolt.websockets.protocol import OPEN
from mojolt.websockets.protocol.base import (
    parse_frame,
    send_binary,
    send_text,
    fail,
)
from mojolt.websockets.protocol.server import ServerProtocol


comptime Raw[T: AnyType] = Pointer[T, MutUntrackedOrigin]


struct Session(Movable):
    var handler: WebSocketHandler
    var protocol: ServerProtocol
    var message: Bytes
    var is_text: Bool
    var output: Bytes

    def __init__(out self, handler: WebSocketHandler, limit: Int):
        self.handler = handler
        self.protocol = ServerProtocol(max_size=limit)
        self.message = Bytes()
        self.is_text = False
        self.output = Bytes()

    def feed(mut self, data: Span[UInt8, _]) raises:
        self.protocol.reader.buffer.extend(data)
        # Обрабатываем кадры по очереди, чтобы ответить на сообщение до
        # следующего кадра закрытия, даже если они пришли в одном пакете.
        while self.protocol.state == OPEN:
            var frame = parse_frame(self.protocol)
            if not frame:
                break
            self.protocol.events.clear()
            ref part = frame.value()
            if not part.is_data():
                continue
            if part.opcode != OpCode.OP_CONT:
                self.is_text = part.opcode == OpCode.OP_TEXT
            self.message.extend(part.data[:])
            if part.fin:
                var msg = WebSocketMessage(self.message^, self.is_text)
                self.message = Bytes()
                var reply = self.handler(msg^)
                if reply.is_text:
                    send_text(self.protocol, reply.data)
                else:
                    send_binary(self.protocol, reply.data)

        ref reader = self.protocol.reader
        if reader.offset > 0:
            var remaining = Bytes(reader.buffer[reader.offset :])
            reader.buffer = remaining^
            reader.offset = 0


def open_session(
    router: Raw[RouterHandlers],
    url: Raw[UInt8],
    url_len: Int,
    headers: Raw[UInt8],
    headers_len: Int,
    limit: Int,
    session: Raw[Raw[Session]],
) -> Int32:
    try:
        var target = Span[UInt8](unsafe_ptr=url, length=url_len)
        var path = String(from_utf8=target)
        var query = path.find("?")
        if query >= 0:
            var stripped = String(path[byte=0:query])
            path = stripped^
        var handler = router[].websockets.get(path)
        if not handler:
            return 404

        # Метод и версию уже проверил llhttp. Mojolt проверяет заголовки
        # и формирует ответ с ключом Sec-WebSocket-Accept.
        var head = Bytes("GET ".as_bytes())
        head.extend(target)
        head.extend(" HTTP/1.1\r\n".as_bytes())
        head.extend(Span[UInt8](unsafe_ptr=headers, length=headers_len))
        head.extend("\r\n".as_bytes())
        var request = HTTPRequest.from_bytes("http://localhost", limit, head[:])
        var state = Session(handler.value(), limit)
        var response = state.protocol.accept(request[0])
        if response.status_code != 101:
            return 400
        state.protocol.send_response(response)
        var owner = OwnedPointer(state^)
        session[] = (owner^).unsafe_take_allocation().unsafe_leak()
        return 101
    except:
        return 400


def feed_session(
    session: Raw[Session],
    data: Raw[UInt8],
    size: Int,
    output: Raw[Raw[UInt8]],
    length: Raw[Int],
) -> Int32:
    ref state = session[]
    try:
        if size > 0:
            state.feed(Span[UInt8](unsafe_ptr=data, length=size))
    except:
        try:
            fail(state.protocol, 1011, "Handler failed")
        except:
            return 0
    # Буфер живёт до следующего чтения. При отложенной записи мост
    # копирует оставшиеся байты и приостанавливает чтение.
    state.output = state.protocol.data_to_send()
    length[] = len(state.output)
    if length[] > 0:
        output[] = state.output.unsafe_ptr().unsafe_origin_cast[
            MutUntrackedOrigin
        ]()
    return Int32(state.protocol.state == OPEN)
