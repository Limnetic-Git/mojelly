# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).

from mojelly.http.request import HTTPRequest
from mojelly.http.response import HTTPResponse
from dto import UserDTO


def dto_validation_test(mut req: HTTPRequest, dto: UserDTO) -> HTTPResponse:
    if dto.age >= 18:
        return HTTPResponse(200, dto.nickname + "is adult")
    else:
        return HTTPResponse(200, dto.nickname + "is not adult")


def user_handler(mut req: HTTPRequest) -> HTTPResponse:
    var user_id = req.get_param("id")
    var resp = HTTPResponse(200, "User ID: " + user_id)
    return resp^
