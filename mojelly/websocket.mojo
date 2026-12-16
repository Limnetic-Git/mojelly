# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).


struct WebSocketMessage(Movable):
    var data: List[UInt8]
    var is_text: Bool

    def __init__(out self, text: String):
        self.data = List[UInt8](text.as_bytes())
        self.is_text = True

    def __init__(out self, var data: List[UInt8], is_text: Bool = False):
        self.data = data^
        self.is_text = is_text

    def text(self) -> String:
        return String(from_utf8_lossy=self.data[:])


comptime WebSocketHandler = def(var WebSocketMessage) thin -> WebSocketMessage
