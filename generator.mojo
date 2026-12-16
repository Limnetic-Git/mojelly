# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).

# Генератор исходного кода приложения Mojelly для каталога build.

from std.os import mkdir
from std.memory.alloc import alloc, dealloc, Layout

comptime USE_MULTITHREAD: Bool = True


def read_user_file(path: String) -> Optional[String]:
    try:
        var file = open(path, "r")
        var content = file.read()
        file.close()
        return Optional[String](content)
    except e:
        print("❌ Error reading file:", path)
        print("   ", e)
        return None


def write_generated_file(path: String, content: String) -> Bool:
    try:
        var file = open(path, "w")
        file.write(content)
        file.close()
        print("✅ Generated:", path)
        return True
    except:
        return False


def span_to_string(span: StringSpan) raises -> String:
    var result = String()
    var bytes = span.as_bytes()
    for i in range(len(bytes)):
        result += chr(Int(bytes[i]))
    return result


def bytes_to_string(bytes_arr: Span[UInt8, _]) raises -> String:
    var result = String()
    for i in range(len(bytes_arr)):
        var b = bytes_arr[i]
        result += chr(Int(b))
    return result


def substring_before(s: String, pos: Int) raises -> String:
    var result = String()
    var bytes = s.as_bytes()
    for i in range(pos):
        if i < len(bytes):
            result += chr(Int(bytes[i]))
    return result


def safe_strip(s: String) raises -> String:
    var trimmed = s.strip()
    return span_to_string(trimmed)


struct SourceQuoteState:
    var quote: UInt8
    var escaped: Bool

    def __init__(out self):
        self.quote = 0
        self.escaped = False

    def consume(mut self, byte: UInt8) -> Bool:
        if self.quote == 0:
            return False
        if self.escaped:
            self.escaped = False
        elif byte == 92:
            self.escaped = True
        elif byte == self.quote:
            self.quote = 0
        return True


def quote_markers() -> Dict[UInt8, UInt8]:
    var markers = Dict[UInt8, UInt8]()
    markers[34] = 34
    markers[39] = 39
    return markers^


def delimiter_deltas(opening: UInt8, closing: UInt8) -> Dict[UInt8, Int]:
    var deltas = Dict[UInt8, Int]()
    deltas[opening] = 1
    deltas[closing] = -1
    return deltas^


def substring_range(s: String, start: Int, end: Int) raises -> String:
    var result = String()
    var bytes = s.as_bytes()
    var i = start
    while i < end and i < len(bytes):
        if i >= 0:
            result += chr(Int(bytes[i]))
        i += 1
    return result


def strip_source_comment(line: String) raises -> String:
    var bytes = line.as_bytes()
    var quotes = quote_markers()
    var quote_state = SourceQuoteState()

    for i in range(len(bytes)):
        var b = bytes[i]
        if quote_state.consume(b):
            continue
        var opening_quote = quotes.get(b, 0)
        if opening_quote != 0:
            quote_state.quote = opening_quote
        elif b == 35:
            return substring_range(line, 0, i)

    return line


def parenthesis_balance(s: String) -> Int:
    var bytes = s.as_bytes()
    var balance = 0
    var quotes = quote_markers()
    var parentheses = delimiter_deltas(40, 41)
    var quote_state = SourceQuoteState()

    for i in range(len(bytes)):
        var b = bytes[i]
        if quote_state.consume(b):
            continue
        var opening_quote = quotes.get(b, 0)
        if opening_quote != 0:
            quote_state.quote = opening_quote
            continue

        balance += parentheses.get(b, 0)

    return balance


def split_top_level_arguments(arguments: String) raises -> List[String]:
    var result = List[String]()
    var current = String()
    var round_depth = 0
    var square_depth = 0
    var curly_depth = 0
    var bytes = arguments.as_bytes()
    var quotes = quote_markers()
    var parentheses = delimiter_deltas(40, 41)
    var square_brackets = delimiter_deltas(91, 93)
    var curly_brackets = delimiter_deltas(123, 125)
    var quote_state = SourceQuoteState()

    for i in range(len(bytes)):
        var b = bytes[i]
        if quote_state.consume(b):
            current += chr(Int(b))
            continue

        var opening_quote = quotes.get(b, 0)
        if opening_quote != 0:
            quote_state.quote = opening_quote
            current += chr(Int(b))
            continue

        round_depth += parentheses.get(b, 0)
        square_depth += square_brackets.get(b, 0)
        curly_depth += curly_brackets.get(b, 0)

        if (
            b == 44
            and round_depth == 0
            and square_depth == 0
            and curly_depth == 0
        ):
            result.append(safe_strip(current))
            current = String()
        else:
            current += chr(Int(b))

    if current != "" or len(result) > 0:
        result.append(safe_strip(current))

    return result^


def find_top_level_byte(s: String, target: UInt8) -> Int:
    var bytes = s.as_bytes()
    var round_depth = 0
    var square_depth = 0
    var curly_depth = 0
    var quotes = quote_markers()
    var parentheses = delimiter_deltas(40, 41)
    var square_brackets = delimiter_deltas(91, 93)
    var curly_brackets = delimiter_deltas(123, 125)
    var quote_state = SourceQuoteState()

    for i in range(len(bytes)):
        var b = bytes[i]
        if quote_state.consume(b):
            continue

        var opening_quote = quotes.get(b, 0)
        if opening_quote != 0:
            quote_state.quote = opening_quote
            continue

        round_depth += parentheses.get(b, 0)
        square_depth += square_brackets.get(b, 0)
        curly_depth += curly_brackets.get(b, 0)

        if (
            b == target
            and round_depth == 0
            and square_depth == 0
            and curly_depth == 0
        ):
            return i

    return -1


def extract_argument_type(argument: String) raises -> String:
    var colon = find_top_level_byte(argument, 58)
    if colon == -1:
        return ""

    var type_expression = substring_range(
        argument, colon + 1, len(argument.as_bytes())
    )
    var equals = find_top_level_byte(type_expression, 61)
    if equals != -1:
        type_expression = substring_range(type_expression, 0, equals)

    return safe_strip(type_expression)


def is_http_request_type(type_name: String) -> Bool:
    if type_name == "HTTPRequest":
        return True

    var position = type_name.rfind("HTTPRequest")
    if position <= 0:
        return False

    var bytes = type_name.as_bytes()
    return position + 11 == len(bytes) and bytes[position - 1] == 46


def extract_handler_dtos(user_code: String) raises -> Dict[String, String]:
    var handler_dtos = Dict[String, String]()
    var lines = user_code.split("\n")
    var signature = String()
    var collecting = False
    var balance = 0

    for line_span in lines:
        var line = strip_source_comment(String(line_span))
        var trimmed = safe_strip(line)

        if not collecting:
            if not trimmed.startswith("def "):
                continue
            signature = trimmed
            balance = parenthesis_balance(trimmed)
            collecting = True
        else:
            signature += " " + trimmed
            balance += parenthesis_balance(trimmed)

        if "(" not in signature or balance > 0:
            continue

        var name_start = signature.find("def ") + 4
        var open_paren = signature.find("(")
        var close_paren = signature.rfind(")")

        if name_start < open_paren and close_paren > open_paren:
            var handler_name = safe_strip(
                substring_range(signature, name_start, open_paren)
            )
            var generic_start = handler_name.find("[")
            if generic_start != -1:
                handler_name = safe_strip(
                    substring_range(handler_name, 0, generic_start)
                )

            var arguments_text = substring_range(
                signature, open_paren + 1, close_paren
            )
            var arguments = split_top_level_arguments(arguments_text)
            var request_position = -1

            for i in range(len(arguments)):
                var argument_type = extract_argument_type(arguments[i])
                if is_http_request_type(argument_type):
                    request_position = i
                    break

            if request_position != -1:
                var i = request_position + 1
                while i < len(arguments):
                    var dto_type = extract_argument_type(arguments[i])
                    if dto_type != "":
                        handler_dtos[handler_name] = dto_type
                        break
                    i += 1
        signature = String()
        collecting = False
        balance = 0

    return handler_dtos^


def extract_all_defs(user_code: String) raises -> Dict[String, Bool]:
    """Собирает ВСЕ имена def в файле, независимо от наличия DTO."""
    var result = Dict[String, Bool]()
    for line_span in user_code.split("\n"):
        var line = strip_source_comment(String(line_span))
        var trimmed = safe_strip(line)
        if not trimmed.startswith("def "):
            continue
        var name_start = trimmed.find("def ") + 4
        var open_paren = trimmed.find("(")
        if name_start < open_paren:
            var name = safe_strip(
                substring_range(trimmed, name_start, open_paren)
            )
            var generic_start = name.find("[")
            if generic_start != -1:
                name = safe_strip(substring_range(name, 0, generic_start))
            result[name] = True
    return result^


def extract_handlers(user_code: String) -> Dict[String, String]:
    var routes = Dict[String, String]()
    var lines = user_code.split("\n")
    var patterns = Dict[String, String]()
    patterns["router.websocket("] = "WS"
    patterns["router.get("] = "GET"
    patterns["router.post("] = "POST"
    patterns["router.put("] = "PUT"
    patterns["router.delete("] = "DELETE"
    patterns["router.patch("] = "PATCH"
    patterns["router.add("] = "GET"
    patterns["router.post_upload("] = "POST"

    for line_span in lines:
        var line = String(line_span)
        var trimmed = line.strip()

        if trimmed == "" or trimmed.startswith("#") or trimmed.startswith("//"):
            continue

        var method = ""
        var path = ""
        var handler = ""
        var found = False
        var is_upload = False

        for pattern in patterns.keys():
            if pattern in trimmed:
                method = patterns.get(pattern, "")
                is_upload = pattern == "router.post_upload("
                var start = trimmed.find(pattern) + len(pattern.as_bytes())
                var end = trimmed.rfind(")")
                if start != -1 and end != -1 and start < end:
                    var args_str = String()
                    var i = start
                    while i < end:
                        args_str += String(trimmed[byte=i])
                        i += 1

                    var args = args_str.split(",")
                    if len(args) >= 2:
                        var path_span = String(args[0]).strip()
                        var path_bytes = path_span.as_bytes()
                        var clean_path_bytes = List[UInt8]()
                        var in_quotes = False
                        for j in range(len(path_bytes)):
                            var b = path_bytes[j]
                            if b == 34:
                                in_quotes = not in_quotes
                            elif not in_quotes and (b == 32 or b == 9):
                                continue
                            else:
                                clean_path_bytes.append(b)

                        try:
                            var clean_span = Span[UInt8](clean_path_bytes)
                            path = bytes_to_string(clean_span)
                        except:
                            path = ""

                        var handler_span = String(args[1]).strip()
                        var handler_bytes = handler_span.as_bytes()
                        var clean_handler_bytes = List[UInt8]()
                        var paren_pos = -1
                        for j in range(len(handler_bytes)):
                            var b = handler_bytes[j]
                            if b == 40:
                                paren_pos = j
                                break
                            if b != 32 and b != 9:
                                clean_handler_bytes.append(b)

                        if paren_pos == -1:
                            try:
                                var clean_span = Span[UInt8](
                                    clean_handler_bytes
                                )
                                handler = bytes_to_string(clean_span)
                            except:
                                handler = ""
                        else:
                            try:
                                var temp_str = bytes_to_string(handler_bytes)
                                handler = substring_before(temp_str, paren_pos)
                                handler = safe_strip(handler)
                            except:
                                handler = ""

                        if path != "" and handler != "":
                            found = True
                            break
                break

        if found and path != "" and handler != "":
            var key = method + ":" + path
            if is_upload:
                key = "UPLOAD:" + key
            routes[key] = handler

    return routes^


def _unquote_arg(raw: String) raises -> String:
    var s = safe_strip(raw)
    var bytes = s.as_bytes()
    if len(bytes) >= 2 and (
        (bytes[0] == 34 and bytes[len(bytes) - 1] == 34)
        or (bytes[0] == 39 and bytes[len(bytes) - 1] == 39)
    ):
        return substring_range(s, 1, len(bytes) - 1)
    return s


def extract_static_mounts(user_code: String) raises -> Dict[String, String]:
    var mounts = Dict[String, String]()
    var pattern = "router.static("

    for line_span in user_code.split("\n"):
        var line = strip_source_comment(String(line_span))
        var trimmed = safe_strip(line)
        if trimmed == "" or pattern not in trimmed:
            continue

        var start = trimmed.find(pattern) + len(pattern.as_bytes())
        var end = trimmed.rfind(")")
        if start == -1 or end == -1 or start >= end:
            continue

        var args_str = substring_range(trimmed, start, end)
        var args = split_top_level_arguments(args_str)
        if len(args) >= 2:
            var prefix = _unquote_arg(args[0])
            var directory = _unquote_arg(args[1])
            if prefix != "" and directory != "":
                mounts[prefix] = directory

    return mounts^


def generate_static_code(mounts: Dict[String, String]) -> String:
    var code = ""
    for prefix in mounts.keys():
        var directory = mounts.get(prefix, "")
        if directory != "":
            code += (
                '    if mojelly_set_static_dir(string_to_c_string("'
                + prefix
                + '"), string_to_c_string("'
                + directory
                + '")) != 0:\n'
                + '        print("⚠️ Failed to mount static dir:", "'
                + prefix
                + '", "->", "'
                + directory
                + '")\n'
            )
    return code


struct ImportInfo:
    var module: String
    var symbols: List[String]
    var aliases: List[String]
    var is_relative: Bool

    def __init__(
        out self,
        var module: String,
        var symbols: List[String],
        var aliases: List[String],
        var is_relative: Bool,
    ):
        self.module = module^
        self.symbols = symbols^
        self.aliases = aliases^
        self.is_relative = is_relative


struct ResolveContext:
    var base_dir: String
    var visited: Dict[String, Bool]
    var code_cache: Dict[String, String]
    var symbol_cache: Dict[String, String]

    def __init__(out self, var base_dir: String):
        self.base_dir = base_dir^
        self.visited = Dict[String, Bool]()
        self.code_cache = Dict[String, String]()
        self.symbol_cache = Dict[String, String]()

    def read_cached(mut self, path: String) -> Optional[String]:
        var cached = self.code_cache.get(path, "")
        if cached != "":
            return Optional[String](cached)
        var content_opt = read_user_file(path)
        if content_opt is None:
            return None
        var content = content_opt.value()
        self.code_cache[path] = content
        return Optional[String](content)


def strip_comment_from_line(line: String) raises -> String:
    var bytes = line.as_bytes()
    var quote_state = SourceQuoteState()
    for i in range(len(bytes)):
        var b = bytes[i]
        if quote_state.consume(b):
            continue
        if b == 34 or b == 39:
            quote_state.quote = b
        elif b == 35:
            return substring_range(line, 0, i)
    return line


def parse_imports(code: String) raises -> List[ImportInfo]:
    var result = List[ImportInfo]()

    for line_span in code.split("\n"):
        var line = String(line_span)
        var stripped = strip_comment_from_line(line)
        line = safe_strip(stripped)

        if not line.startswith("from "):
            continue

        var import_pos = line.find(" import ")
        if import_pos == -1:
            continue

        var module_part = substring_range(line, 5, import_pos)
        var module = safe_strip(module_part)

        var symbols_start = import_pos + 8
        var line_len = len(line.as_bytes())
        var symbols_part = substring_range(line, symbols_start, line_len)
        var symbols_str = safe_strip(symbols_part)

        var is_relative = module.startswith(".")

        var symbols = List[String]()
        var aliases = List[String]()

        if symbols_str == "*":
            symbols.append("*")
            aliases.append("*")
        else:
            var syms_list = symbols_str.split(",")
            for sym_span in syms_list:
                var sym_str = String(sym_span)
                var sym = safe_strip(sym_str)
                if sym == "":
                    continue

                var as_pos = sym.find(" as ")
                if as_pos == -1:
                    symbols.append(sym)
                    aliases.append(sym)
                else:
                    var orig_part = substring_range(sym, 0, as_pos)
                    var orig = safe_strip(orig_part)

                    var alias_start = as_pos + 4
                    var sym_len = len(sym.as_bytes())
                    var alias_part = substring_range(sym, alias_start, sym_len)
                    var import_alias = safe_strip(alias_part)

                    if orig != "" and import_alias != "":
                        symbols.append(orig)
                        aliases.append(import_alias)

        if len(symbols) > 0:
            result.append(
                ImportInfo(
                    module=module,
                    symbols=symbols^,
                    aliases=aliases^,
                    is_relative=is_relative,
                )
            )

    return result^


def resolve_import_path(
    import_info: ImportInfo,
    base_dir: String,
) -> Optional[String]:
    var m = import_info.module

    if m == "mojelly" or m.startswith("mojelly."):
        return None
    if m == "std" or m.startswith("std."):
        return None
    if m == "sys" or m.startswith("sys."):
        return None

    var prefix = base_dir

    if import_info.is_relative:
        var bytes = m.as_bytes()
        var dots = 0
        while dots < len(bytes) and bytes[dots] == 46:
            dots += 1
        var parent_levels = dots - 1
        var rest = String(m[byte = dots : len(bytes)])
        var rel = rest.replace(".", "/")

        for _ in range(parent_levels):
            var last_slash = prefix.rfind("/")
            if last_slash > 0:
                var new_prefix = String(prefix[byte = 0 : last_slash + 1])
                prefix = new_prefix
            else:
                prefix = ""
        var candidate = prefix + rel + ".mojo"
        try:
            var f = open(candidate, "r")
            f.close()
            return Optional[String](candidate)
        except:
            return None
    else:
        var candidate = prefix + m.replace(".", "/") + ".mojo"
        try:
            var f = open(candidate, "r")
            f.close()
            return Optional[String](candidate)
        except:
            var init_candidate = prefix + m.replace(".", "/") + "/__init__.mojo"
            try:
                var f2 = open(init_candidate, "r")
                f2.close()
                return Optional[String](init_candidate)
            except:
                return None


def find_dto_in_file(
    mut ctx: ResolveContext,
    file_path: String,
    handler: String,
) raises -> String:
    if ctx.visited.get(file_path, False):
        return ""
    ctx.visited[file_path] = True

    var cache_key = file_path + ":" + handler
    var cached = ctx.symbol_cache.get(cache_key, "")
    if cached != "":
        return cached

    var code_opt = ctx.read_cached(file_path)
    if code_opt is None:
        return ""
    var code = code_opt.value()

    var dtos = extract_handler_dtos(code)
    var dto = dtos.get(handler, "")
    if dto != "":
        ctx.symbol_cache[cache_key] = dto
        return dto

    var base_dir = ""
    var slash_pos = file_path.rfind("/")
    if slash_pos != -1:
        base_dir = String(file_path[byte = 0 : slash_pos + 1])

    var imports = parse_imports(code)
    for imp_idx in range(len(imports)):
        ref imp = imports[imp_idx]
        var matching_orig = ""
        for i in range(len(imp.symbols)):
            if imp.aliases[i] == handler or imp.symbols[i] == handler:
                matching_orig = imp.symbols[i]
                break
            if imp.symbols[i] == "*":
                matching_orig = handler
                break

        if matching_orig == "":
            continue

        var imported_path_opt = resolve_import_path(imp, base_dir)
        if imported_path_opt is None:
            continue

        var imported_path = imported_path_opt.value()
        var found_dto = find_dto_in_file(ctx, imported_path, matching_orig)
        if found_dto != "":
            ctx.symbol_cache[cache_key] = found_dto
            return found_dto

    return ""


def generated_dto_wrapper_name(handler: String) -> String:
    var result = "__mojelly_dto_"
    var bytes = handler.as_bytes()

    for i in range(len(bytes)):
        var b = bytes[i]
        if (
            (b >= 48 and b <= 57)
            or (b >= 65 and b <= 90)
            or (b >= 97 and b <= 122)
            or b == 95
        ):
            result += chr(Int(b))
        else:
            result += "_"

    return result


def generate_dto_wrappers_code(
    routes: Dict[String, String], handler_dtos: Dict[String, String]
) -> String:
    var code = ""
    var generated = Dict[String, String]()

    for key in routes.keys():
        if key.startswith("WS:"):
            continue
        var handler = routes.get(key, "")
        var dto_type = handler_dtos.get(handler, "")
        if handler == "" or dto_type == "" or generated.get(handler, "") != "":
            continue

        var wrapper = generated_dto_wrapper_name(handler)
        code += "def " + wrapper + "(mut req: HTTPRequest) -> HTTPResponse:\n"
        code += (
            '    var payload = req.query.to_json() if req.method == "GET"'
            " else req.body\n"
        )
        code += "    var dto_opt = try_from_json[" + dto_type + "](payload)\n"
        code += "    if not dto_opt:\n"
        code += (
            '        var err_msg = "Invalid query parameters" if req.method =='
            ' "GET" else "Invalid JSON body"\n'
        )
        code += "        return HTTPResponse(400, err_msg)\n"
        code += "    var dto = dto_opt.take()\n"
        code += "    return " + handler + "(req, dto^)\n\n"
        generated[handler] = wrapper
    return code


def _is_dynamic_route(path: String) -> Bool:
    var bytes = path.as_bytes()
    var n = len(bytes)
    var i = 0
    while i < n:
        if bytes[i] == 47:  # '/'
            i += 1
            continue
        if bytes[i] == 58 or bytes[i] == 42:  # ':' or '*'
            return True
        while i < n and bytes[i] != 47:
            i += 1
    return False


def generate_dispatch_code(
    routes: Dict[String, String], handler_dtos: Dict[String, String]
) -> String:
    var method_names = List[String]()
    method_names.append("GET")
    method_names.append("POST")
    method_names.append("PUT")
    method_names.append("DELETE")
    method_names.append("PATCH")

    var method_ids = List[Int]()
    method_ids.append(1)
    method_ids.append(2)
    method_ids.append(3)
    method_ids.append(4)
    method_ids.append(5)

    var code = "@always_inline\n"
    code += "def __mojelly_dispatch(\n"
    code += "    router: Pointer[RouterHandlers, MutUntrackedOrigin],\n"
    code += "    method_id: UInt8,\n"
    code += "    url_ptr: C_UInt8,\n"
    code += "    path_len: Int,\n"
    code += "    mut request: HTTPRequest,\n"
    code += ") -> HTTPResponse:\n"

    var any_method = False
    for m_idx in range(len(method_names)):
        var target_method = method_names[m_idx]
        var target_id = method_ids[m_idx]

        var m_paths = List[String]()
        var m_handlers = List[String]()
        var lengths = List[Int]()

        for orig_key in routes.keys():
            var key = orig_key
            if key.startswith("UPLOAD:"):
                var stripped = String(key[byte = 7 : len(key.as_bytes())])
                key = stripped^
            var colon = key.find(":")
            if colon == -1:
                continue
            var method = String(key[byte=0:colon])
            if method != target_method:
                continue
            var path = String(key[byte = colon + 1 : len(key.as_bytes())])
            if _is_dynamic_route(path):
                continue
            var handler = routes.get(orig_key, "")
            if handler == "":
                continue
            var registered_handler = handler
            if handler_dtos.get(handler, "") != "":
                registered_handler = generated_dto_wrapper_name(handler)

            m_paths.append(path)
            m_handlers.append(registered_handler)

            var plen = len(path.as_bytes())
            var seen = False
            for li in range(len(lengths)):
                if lengths[li] == plen:
                    seen = True
                    break
            if not seen:
                lengths.append(plen)

        if len(lengths) == 0:
            continue

        var kw = "    elif " if any_method else "    if "
        any_method = True
        code += kw + "method_id == " + String(target_id) + ":\n"

        for l_idx in range(len(lengths)):
            var plen = lengths[l_idx]
            var lkw = "        elif " if l_idx > 0 else "        if "
            code += lkw + "path_len == " + String(plen) + ":\n"
            for r_idx in range(len(m_paths)):
                if len(m_paths[r_idx].as_bytes()) == plen:
                    code += (
                        '            if _bytes_eq(url_ptr, "'
                        + m_paths[r_idx]
                        + '"):\n'
                        + "                return "
                        + m_handlers[r_idx]
                        + "(request)\n"
                    )

    code += "    return router[].handle(request)\n"
    return code


def generate_routes_code(
    routes: Dict[String, String], handler_dtos: Dict[String, String]
) -> String:
    var code = ""
    var keys = List[String]()

    for key in routes.keys():
        keys.append(key)

    for i in range(len(keys)):
        var key = keys[i]
        var is_upload = key.startswith("UPLOAD:")
        if is_upload:
            var stripped = String(key[byte = 7 : len(key.as_bytes())])
            key = stripped^

        var colon = key.find(":")
        var method = String(key[byte=0:colon])
        var path = String(key[byte = colon + 1 : len(key.as_bytes())])
        var handler = routes.get(keys[i], "")
        if handler != "":
            if method == "WS":
                code += (
                    '    router_ptr[].websocket("'
                    + path
                    + '", '
                    + handler
                    + ")\n"
                )
                continue
            var registered_handler = handler
            if handler_dtos.get(handler, "") != "":
                registered_handler = generated_dto_wrapper_name(handler)

            if is_upload:
                code += (
                    "    mojelly_register_upload_route("
                    + 'string_to_c_string("'
                    + method
                    + '"), '
                    + 'string_to_c_string("'
                    + path
                    + '"))\n'
                )
                code += (
                    '    router_ptr[].post_upload("'
                    + path
                    + '", '
                    + registered_handler
                    + ")\n"
                )
            else:
                code += (
                    '    router_ptr[].add("'
                    + method
                    + '", "'
                    + path
                    + '", '
                    + registered_handler
                    + ")\n"
                )
    return code


def generate_server(user_file: String) -> Optional[String]:
    var user_code_opt = read_user_file(user_file)
    if user_code_opt is None:
        return None
    var user_code = user_code_opt.value()
    var routes = extract_handlers(user_code)
    var handler_dtos: Dict[String, String]
    try:
        handler_dtos = extract_handler_dtos(user_code)
    except e:
        print("Error parsing handler signatures:")
        print("   ", e)
        return None

    var static_mounts: Dict[String, String]
    try:
        static_mounts = extract_static_mounts(user_code)
    except e:
        print("Error parsing static mounts:")
        print("   ", e)
        return None

    var base_dir = ""
    var slash_pos = user_file.rfind("/")
    if slash_pos != -1:
        base_dir = String(user_file[byte = 0 : slash_pos + 1])

    var ctx = ResolveContext(base_dir=base_dir^)

    var local_defs: Dict[String, Bool]
    try:
        local_defs = extract_all_defs(user_code)
    except e:
        print("Error extracting defs:")
        print("   ", e)
        return None

    for key in routes.keys():
        if key.startswith("WS:"):
            continue
        var handler = routes.get(key, "")
        if handler == "":
            continue
        if handler_dtos.get(handler, "") != "":
            continue
        if local_defs.get(handler, False):
            continue
        ctx.visited = Dict[String, Bool]()
        try:
            var dto = find_dto_in_file(ctx, user_file, handler)
            if dto != "":
                handler_dtos[handler] = dto
            else:
                print(
                    "⚠️ No DTO found for handler:",
                    handler,
                    (
                        "! This likely won't have an impact, but it is better"
                        " to use an explicit import for the DTO instead of `*`."
                        " (NEVERMIND, THIS WARNING IS BROKEN)"
                    ),
                )

        except e:
            print("⚠️ Error resolving DTO for", handler, ":", e)

    var dto_wrappers_code = generate_dto_wrappers_code(routes, handler_dtos)
    var dispatch_code = generate_dispatch_code(routes, handler_dtos)
    var routes_code = generate_routes_code(routes, handler_dtos)
    routes_code += generate_static_code(static_mounts)
    var json_import = String()
    if dto_wrappers_code != "":
        json_import = "from emberjson import try_from_json"
    var main_code_by_mode = Dict[Bool, String]()

    main_code_by_mode[
        True
    ] = """
def main():
    print("🍇 Mojelly HTTP Server (Multithreaded)")

    var port: Int32 = 8080
    var num_threads: Int32 = 0

    var layout = Layout[RouterHandlers].single()
    var alloc_result = alloc(layout)
    var router_ptr = alloc_result^.unsafe_leak()
    router_ptr[] = RouterHandlers()

ROUTES_PLACEHOLDER

    var router_void = router_ptr.unsafe_bitcast[NoneType]()
    var router_void_fixed = router_void.unsafe_origin_cast[MutUntrackedOrigin]()
    mojelly_set_router(router_void_fixed)

    pthread_create_wrapper(port, router_void_fixed, num_threads)

    print("✅ Worker threads started")
    print("🚀 Server listening on port", port)

    wait_for_shutdown()
"""
    main_code_by_mode[
        False
    ] = """
def main():
    print("🍇 Mojelly HTTP Server (Single-threaded)")

    var port: Int32 = 8080
    var router = RouterHandlers()

ROUTES_PLACEHOLDER

    var server = HTTPServer(router^)
    server.listen(port)
    server.run()
"""
    var main_code = main_code_by_mode.get(USE_MULTITHREAD, "")

    var template = (
        """
# ============================================================
# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).
# Файл создан генератором Mojelly 🍇
# ============================================================

from mojelly.http.request import HTTPRequest, MultipartData, FilePart
from mojelly.http.response import HTTPResponse, get_status_phrase, _has_crlf
JSON_IMPORT_PLACEHOLDER
from mojelly.core.router_handlers import RouterHandlers
from mojelly.core.websocket_bridge import Session, Raw, open_session, feed_session
from std.memory import OwnedPointer
from std.memory import Pointer, unsafe_memcpy
from std.memory.alloc import alloc, dealloc, Layout, ThinAllocation
from std.ffi import external_call
from std.time import sleep

# ============================================================
# Код приложения
# ============================================================

from USER_FILE import *

# ============================================================
# Обёртки обработчиков DTO
# ============================================================

DTO_WRAPPERS_PLACEHOLDER
# ============================================================
# Псевдонимы типов
# ============================================================

comptime C_void = Pointer[NoneType, MutUntrackedOrigin]
comptime C_UInt8 = Pointer[UInt8, MutUntrackedOrigin]
comptime C_uv_loop = Pointer[uv_loop_t, MutUntrackedOrigin]
comptime C_uv_tcp = Pointer[uv_tcp_t, MutUntrackedOrigin]

# ============================================================
# Структуры для C должны соответствовать c_form_field_t и c_file_part_t
# ============================================================

struct uv_loop_t:
    var _data: Pointer[UInt8, MutUntrackedOrigin]

struct uv_tcp_t:
    var _data: Pointer[UInt8, MutUntrackedOrigin]

@fieldwise_init
struct CFormField(Movable):
    var name: C_UInt8
    var value: C_UInt8
    var value_len: UInt64

@fieldwise_init
struct CFilePart(Movable):
    var name: C_UInt8
    var filename: C_UInt8
    var content_type: C_UInt8
    var path: C_UInt8
    var size: UInt64

# ============================================================
# Обёртки функций C
# ============================================================

def uv_loop_create_wrapper() -> C_uv_loop:
    return external_call["uv_loop_create_wrapper", C_uv_loop]()

def uv_loop_destroy_wrapper(loop: C_uv_loop) -> None:
    external_call["uv_loop_destroy_wrapper", NoneType, C_uv_loop](loop)

def uv_tcp_init_wrapper(loop: C_uv_loop, tcp: C_uv_tcp) -> None:
    external_call["uv_tcp_init_wrapper", NoneType, C_uv_loop, C_uv_tcp](loop, tcp)

def uv_tcp_bind_wrapper(tcp: C_uv_tcp, ip: C_UInt8, port: Int32) -> None:
    external_call["uv_tcp_bind_wrapper", NoneType, C_uv_tcp, C_UInt8, Int32](tcp, ip, port)

def uv_listen_wrapper(tcp: C_uv_tcp, backlog: Int32) -> None:
    external_call["uv_listen_wrapper", NoneType, C_uv_tcp, Int32](tcp, backlog)

def uv_run_wrapper(loop: C_uv_loop) -> None:
    external_call["uv_run_wrapper", NoneType, C_uv_loop](loop)

def uv_read_start_wrapper(client: C_uv_tcp) -> None:
    external_call["uv_read_start_wrapper", NoneType, C_uv_tcp](client)

def uv_write_wrapper(client: C_uv_tcp, data: C_UInt8, len: UInt64) -> None:
    external_call["uv_write_wrapper", NoneType, C_uv_tcp, C_UInt8, UInt64](client, data, len)

def uv_close_wrapper(client: C_uv_tcp) -> None:
    external_call["uv_close_wrapper", NoneType, C_uv_tcp](client)

def mojelly_set_router(router: C_void) -> None:
    external_call["mojelly_set_router", NoneType, C_void](router)

def mojelly_register_upload_route(method: C_UInt8, path: C_UInt8) -> None:
    external_call["mojelly_register_upload_route", NoneType, C_UInt8, C_UInt8](method, path)

def mojelly_set_static_dir(prefix: C_UInt8, directory: C_UInt8) -> Int32:
    return external_call["mojelly_set_static_dir", Int32, C_UInt8, C_UInt8](prefix, directory)

def pthread_create_wrapper(port: Int32, router: C_void, num_threads: Int32) -> None:
    external_call["pthread_create_wrapper", NoneType, Int32, C_void, Int32](port, router, num_threads)

def wait_for_shutdown() -> None:
    external_call["wait_for_shutdown", NoneType]()

def mojelly_free_response(ptr: C_UInt8) -> None:
    external_call["mojelly_free_response", NoneType, C_UInt8](ptr)

# ============================================================
# Вспомогательные функции
# ============================================================

def c_string_to_string(ptr: C_UInt8) -> String:
    var len = 0
    while ptr.unsafe_offset(len)[] != 0:
        len += 1
    return bytes_to_string(ptr, len)

def bytes_to_string(ptr: C_UInt8, len: Int) -> String:
    if len == 0:
        return ""
    var span = Span[UInt8](unsafe_ptr=ptr, length=len)
    var slice = StringSlice(unsafe_from_utf8=span)
    return String(slice)

def string_to_c_string(s: String) -> C_UInt8:
    var bytes = s.as_bytes()
    var n = len(bytes)
    var ptr = external_call["malloc", C_UInt8, UInt64](UInt64(n + 1))
    if n > 0:
        unsafe_memcpy(dest=ptr, src=bytes.unsafe_ptr(), count=n)
    ptr.unsafe_offset(n).unsafe_write(0)
    return ptr

@always_inline
def _find_query_pos(ptr: C_UInt8, length: Int) -> Int:
    for i in range(length):
        if ptr.unsafe_offset(i)[] == 63:  # '?'
            return i
    return length

@always_inline
def _bytes_eq(ptr: C_UInt8, lit: StaticString) -> Bool:
    var b = lit.as_bytes()
    var n = len(b)
    for i in range(n):
        if ptr.unsafe_offset(i)[] != b[i]:
            return False
    return True

@always_inline
def _write_span(dst: C_UInt8, mut pos: Int, bytes: Span[UInt8, _]):
    var n = len(bytes)
    if n == 0:
        return
    unsafe_memcpy(
        dest=dst.unsafe_offset(pos),
        src=bytes.unsafe_ptr(),
        count=n,
    )
    pos += n

@always_inline
def _write_lit(dst: C_UInt8, mut pos: Int, s: StaticString):
    _write_span(dst, pos, s.as_bytes())

@always_inline
def _write_str(dst: C_UInt8, mut pos: Int, s: String):
    _write_span(dst, pos, s.as_bytes())

def _write_str_no_crlf(dst: C_UInt8, mut pos: Int, s: String):
    if not _has_crlf(s):
        _write_span(dst, pos, s.as_bytes())
        return
    var bytes = s.as_bytes()
    for i in range(len(bytes)):
        var b = bytes[i]
        if b != 13 and b != 10:
            dst.unsafe_offset(pos).unsafe_write(b)
            pos += 1

@always_inline
def _write_uint(dst: C_UInt8, mut pos: Int, value: Int):
    if value == 0:
        dst.unsafe_offset(pos).unsafe_write(UInt8(48))
        pos += 1
        return
    var v = value
    if v < 0:
        dst.unsafe_offset(pos).unsafe_write(UInt8(45))
        pos += 1
        v = -v
    var start = pos
    while v > 0:
        dst.unsafe_offset(pos).unsafe_write(UInt8(48 + (v % 10)))
        pos += 1
        v //= 10
    var l = start
    var r = pos - 1
    while l < r:
        var tmp = dst.unsafe_offset(l)[]
        dst.unsafe_offset(l).unsafe_write(dst.unsafe_offset(r)[])
        dst.unsafe_offset(r).unsafe_write(tmp)
        l += 1
        r -= 1

# ============================================================
# Выбор маршрута при компиляции
# ============================================================

DISPATCH_PLACEHOLDER
# ============================================================
# Составные данные из массива FFI без JSON
# ============================================================

def _build_multipart(
    form_ptr: Pointer[CFormField, MutUntrackedOrigin],
    form_count: UInt64,
    files_ptr: Pointer[CFilePart, MutUntrackedOrigin],
    file_count: UInt64,
) -> Optional[MultipartData]:
    try:
        if form_count == 0 and file_count == 0:
            return None
        var mp = MultipartData()
        for i in range(Int(form_count)):
            ref f = form_ptr.unsafe_offset(i)[]
            var name = c_string_to_string(f.name)
            var value = bytes_to_string(f.value, Int(f.value_len))
            mp.form[name] = value
        for i in range(Int(file_count)):
            ref f = files_ptr.unsafe_offset(i)[]
            mp.files.append(FilePart(
                name=c_string_to_string(f.name),
                filename=c_string_to_string(f.filename),
                content_type=c_string_to_string(f.content_type),
                size=Int(f.size),
                path=c_string_to_string(f.path),
            ))
        return Optional[MultipartData](mp^)
    except:
        return None

# ============================================================
# Обработчики WebSocket и HTTP
# ============================================================

@export
def mojo_ws_open(
    router: Raw[RouterHandlers], url: C_UInt8, url_len: Int,
    headers: C_UInt8, headers_len: Int, limit: Int, session: Raw[Raw[Session]],
) abi("C") -> Int32:
    return open_session(router, url, url_len, headers, headers_len, limit, session)

@export
def mojo_ws_feed(
    session: Raw[Session], data: C_UInt8, size: Int,
    output: Raw[C_UInt8], length: Raw[Int],
) abi("C") -> Int32:
    return feed_session(session, data, size, output, length)

@export
def mojo_ws_free(session: Raw[Session]) abi("C"):
    _ = OwnedPointer[Session](unsafe_from_raw_pointer=session)

@export
def mojo_handler(
    router_ptr: Optional[Pointer[RouterHandlers, MutUntrackedOrigin]],
    url_ptr: C_UInt8,
    method_ptr: C_UInt8,
    headers_ptr: C_UInt8,
    body_ptr: C_UInt8,
    out_len: Pointer[UInt64, MutUntrackedOrigin],
    out_ownership: Pointer[Int32, MutUntrackedOrigin],
    url_len: UInt64,
    method_len: UInt64,
    headers_len: UInt64,
    body_len: UInt64,
    method_id: UInt8,
    keep_alive: Int32,
    scratch_ptr: C_UInt8,
    scratch_cap: UInt64,
    form_ptr: Pointer[CFormField, MutUntrackedOrigin],
    form_count: UInt64,
    files_ptr: Pointer[CFilePart, MutUntrackedOrigin],
    file_count: UInt64
) abi("C") -> C_UInt8:
    if not router_ptr:
        var err_lit: StaticString = "HTTP/1.1 500 Internal Server Error\\r\\nContent-Length: 0\\r\\nConnection: close\\r\\n\\r\\n"
        var err_len = len(err_lit.as_bytes())
        out_len[] = UInt64(err_len)
        if UInt64(err_len) <= scratch_cap:
            var pos = 0
            _write_lit(scratch_ptr, pos, err_lit)
            out_ownership[] = 2
            return scratch_ptr
        out_ownership[] = 0
        return string_to_c_string(String(err_lit))

    var router = router_ptr.value()
    var ulen = Int(url_len)
    var path_len = _find_query_pos(url_ptr, ulen)

    var request = HTTPRequest(
        url_ptr=url_ptr,
        url_len=ulen,
        path_len=path_len,
        method_id=method_id,
        method_ptr=method_ptr,
        method_len=Int(method_len),
        headers_ptr=headers_ptr,
        headers_len=Int(headers_len),
        body_ptr=body_ptr,
        body_len=Int(body_len),
    )
    if form_count > 0 or file_count > 0:
        request.multipart = _build_multipart(form_ptr, form_count, files_ptr, file_count)

    var router_response = __mojelly_dispatch(router, method_id, url_ptr, path_len, request)

    var resp_body_len = router_response.body.byte_length()
    var has_headers = len(router_response.headers) > 0
    var has_cookies = len(router_response.cookies) > 0

    var est_len = 160 + router_response.content_type.byte_length() + resp_body_len
    if has_headers:
        for header_key in router_response.headers.keys():
            est_len += header_key.byte_length() + router_response.headers.get(header_key, "").byte_length() + 4
    if has_cookies:
        for cookie in router_response.cookies:
            est_len += 14 + cookie.byte_length()

    var dst: C_UInt8
    if UInt64(est_len) <= scratch_cap:
        dst = scratch_ptr
        out_ownership[] = 2
    else:
        dst = external_call["malloc", C_UInt8, UInt64](UInt64(est_len))
        out_ownership[] = 0

    var pos = 0
    if router_response.status == 200:
        ref ct = router_response.content_type
        if ct == "application/json":
            _write_lit(dst, pos, "HTTP/1.1 200 OK\\r\\nContent-Type: application/json\\r\\nContent-Length: ")
        elif ct == "text/plain":
            _write_lit(dst, pos, "HTTP/1.1 200 OK\\r\\nContent-Type: text/plain\\r\\nContent-Length: ")
        elif ct == "text/html":
            _write_lit(dst, pos, "HTTP/1.1 200 OK\\r\\nContent-Type: text/html\\r\\nContent-Length: ")
        elif ct == "text/css":
            _write_lit(dst, pos, "HTTP/1.1 200 OK\\r\\nContent-Type: text/css\\r\\nContent-Length: ")
        elif ct == "application/javascript":
            _write_lit(dst, pos, "HTTP/1.1 200 OK\\r\\nContent-Type: application/javascript\\r\\nContent-Length: ")
        else:
            _write_lit(dst, pos, "HTTP/1.1 200 OK\\r\\nContent-Type: ")
            _write_str_no_crlf(dst, pos, ct)
            _write_lit(dst, pos, "\\r\\nContent-Length: ")
    else:
        _write_lit(dst, pos, "HTTP/1.1 ")
        _write_uint(dst, pos, Int(router_response.status))
        _write_lit(dst, pos, " ")
        _write_str(dst, pos, get_status_phrase(router_response.status))
        _write_lit(dst, pos, "\\r\\nContent-Type: ")
        _write_str_no_crlf(dst, pos, router_response.content_type)
        _write_lit(dst, pos, "\\r\\nContent-Length: ")

    _write_uint(dst, pos, resp_body_len)

    if not has_headers and not has_cookies:
        if keep_alive != 0:
            _write_lit(dst, pos, "\\r\\nConnection: keep-alive\\r\\n\\r\\n")
        else:
            _write_lit(dst, pos, "\\r\\nConnection: close\\r\\n\\r\\n")
    else:
        if keep_alive != 0:
            _write_lit(dst, pos, "\\r\\nConnection: keep-alive\\r\\n")
        else:
            _write_lit(dst, pos, "\\r\\nConnection: close\\r\\n")

        if has_headers:
            for header_key in router_response.headers.keys():
                if _has_crlf(header_key) or header_key.find(":") != -1:
                    continue
                _write_str(dst, pos, header_key)
                _write_lit(dst, pos, ": ")
                _write_str_no_crlf(dst, pos, router_response.headers.get(header_key, ""))
                _write_lit(dst, pos, "\\r\\n")

        if has_cookies:
            for cookie in router_response.cookies:
                if _has_crlf(cookie):
                    continue
                _write_lit(dst, pos, "Set-Cookie: ")
                _write_str(dst, pos, cookie)
                _write_lit(dst, pos, "\\r\\n")

        _write_lit(dst, pos, "\\r\\n")

    _write_span(dst, pos, router_response.body.as_bytes())

    out_len[] = UInt64(pos)
    return dst

# ============================================================
# HTTPServer
# ============================================================

struct HTTPServer:
    var loop: C_uv_loop
    var server: C_uv_tcp
    var router: RouterHandlers
    var is_running: Bool

    def __init__(out self, mut router: RouterHandlers):
        self.loop = uv_loop_create_wrapper()
        var server_layout = Layout[uv_tcp_t].single()
        var server_alloc = alloc(server_layout)
        self.server = server_alloc^.unsafe_leak()

        uv_tcp_init_wrapper(self.loop, self.server)

        self.router = router^
        router = RouterHandlers()

        var router_ptr = Pointer(to=self.router).as_unsafe_any_origin()
        var router_ptr_void = router_ptr.unsafe_bitcast[NoneType]()
        var router_ptr_void_fixed = router_ptr_void.unsafe_origin_cast[MutUntrackedOrigin]()
        mojelly_set_router(router_ptr_void_fixed)

        self.is_running = False

    def __deinit__(deinit self):
        uv_loop_destroy_wrapper(self.loop)
        dealloc(ThinAllocation(unsafe_owned_ptr=self.server).unsafe_with_layout(Layout[uv_tcp_t].single()))

    def listen(mut self, port: Int32, host: String = "0.0.0.0"):
        var ip_cstr = string_to_c_string(host)
        uv_tcp_bind_wrapper(self.server, ip_cstr, port)
        uv_listen_wrapper(self.server, 128)
        self.is_running = True

    def run(self):
        if self.is_running:
            uv_run_wrapper(self.loop)

# ============================================================
# Точка входа
# ============================================================

"""
        + main_code
        + """
"""
    )

    template = template.replace(
        "USER_FILE", user_file.replace(".mojo", "").replace("/", ".")
    )
    template = template.replace("JSON_IMPORT_PLACEHOLDER", json_import)
    template = template.replace("DTO_WRAPPERS_PLACEHOLDER", dto_wrappers_code)
    template = template.replace("DISPATCH_PLACEHOLDER", dispatch_code)
    template = template.replace("ROUTES_PLACEHOLDER", routes_code)
    return Optional[String](template)


def main():
    var modes = Dict[Bool, String]()
    modes[True] = "MULTITHREADED"
    modes[False] = "SINGLE-THREADED"
    var mode = modes.get(USE_MULTITHREAD, "")
    print("🔧 Generating server code...")
    print("   Mode:", mode)

    var user_file = "examples/my_app.mojo"
    var generated_code_opt = generate_server(user_file)

    if generated_code_opt is None:
        print("❌ Generation failed!")
        return

    var generated_code = generated_code_opt.value()

    try:
        mkdir("build")
        print("✅ Created build directory")
    except:
        pass

    var success = write_generated_file(
        "build/app_generated.mojo", generated_code
    )
    if success:
        print("📦 Run: ./build.sh")
    else:
        print("❌ Build failed!")
