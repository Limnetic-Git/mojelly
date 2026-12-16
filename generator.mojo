# This script is generating final code of your product with Mojelly 🍇
# Final code is in build directory

from std.os import mkdir
from std.memory.alloc import alloc, dealloc, Layout

comptime USE_MULTITHREAD: Bool = True
comptime GENERATE_OPENAPI: Bool = True
comptime SERVE_OPENAPI_DOCS: Bool = True
comptime OPENAPI_TITLE: StaticString = "Mojelly API"
comptime OPENAPI_VERSION: StaticString = "0.1.0"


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


# ============================================================
# OPENAPI 3.1.0 GENERATOR (JSON + YAML + /docs)
# ============================================================


struct StructField(Copyable, Movable):
    var name: String
    var field_type: String
    var required: Bool

    def __init__(out self, name: String, field_type: String, required: Bool):
        self.name = name.copy()
        self.field_type = field_type.copy()
        self.required = required


struct StructDef(Copyable, Movable):
    var name: String
    var fields: List[StructField]

    def __init__(out self, name: String, var fields: List[StructField]):
        self.name = name.copy()
        self.fields = fields^


struct ResolvedStruct(Copyable, Movable):
    var schema: StructDef
    var source_file: String

    def __init__(out self, var schema: StructDef, source_file: String):
        self.schema = schema^
        self.source_file = source_file.copy()


struct OpenAPIResponse(Copyable, Movable):
    var status: String
    var schema_type: String
    var description: String

    def __init__(
        out self, status: String, schema_type: String, description: String
    ):
        self.status = status.copy()
        self.schema_type = schema_type.copy()
        self.description = description.copy()


struct HandlerDoc(Copyable, Movable):
    var summary: String
    var description: String
    var tags: List[String]
    var responses: List[OpenAPIResponse]
    var deprecated: Bool

    def __init__(out self):
        self.summary = ""
        self.description = ""
        self.tags = List[String]()
        self.responses = List[OpenAPIResponse]()
        self.deprecated = False


struct ParsedPath(Copyable, Movable):
    var openapi_path: String
    var params: List[String]

    def __init__(out self, openapi_path: String, var params: List[String]):
        self.openapi_path = openapi_path.copy()
        self.params = params^


struct OpenAPIRoute(Copyable, Movable):
    var method: String
    var raw_path: String
    var openapi_path: String
    var path_params: List[String]
    var handler: String
    var dto_type: String
    var is_upload: Bool
    var doc: HandlerDoc

    def __init__(
        out self,
        method: String,
        raw_path: String,
        openapi_path: String,
        var path_params: List[String],
        handler: String,
        dto_type: String,
        is_upload: Bool,
        var doc: HandlerDoc,
    ):
        self.method = method.copy()
        self.raw_path = raw_path.copy()
        self.openapi_path = openapi_path.copy()
        self.path_params = path_params^
        self.handler = handler.copy()
        self.dto_type = dto_type.copy()
        self.is_upload = is_upload
        self.doc = doc^


def _utf8_slice(s: String, start: Int, end: Int) -> String:
    var bytes = s.as_bytes()
    var n = len(bytes)
    var a = start if start >= 0 else 0
    var b = end if end <= n else n
    if a >= b:
        return ""
    return String(StringSlice(unsafe_from_utf8=bytes[a:b]))


def _trim_utf8(s: String) -> String:
    var bytes = s.as_bytes()
    var a = 0
    var b = len(bytes)
    while a < b and (
        bytes[a] == 32 or bytes[a] == 9 or bytes[a] == 13 or bytes[a] == 10
    ):
        a += 1
    while b > a and (
        bytes[b - 1] == 32
        or bytes[b - 1] == 9
        or bytes[b - 1] == 13
        or bytes[b - 1] == 10
    ):
        b -= 1
    if a >= b:
        return ""
    return String(StringSlice(unsafe_from_utf8=bytes[a:b]))


def _leading_indent(line: String) -> Int:
    var bytes = line.as_bytes()
    var indent = 0
    for i in range(len(bytes)):
        if bytes[i] == 32:
            indent += 1
        elif bytes[i] == 9:
            indent += 4
        else:
            break
    return indent


def _repeat_spaces(count: Int) -> String:
    var res = String()
    for _ in range(count):
        res += " "
    return res^


def _hex_nibble(v: Int) -> String:
    if v < 10:
        return chr(48 + v)
    return chr(97 + v - 10)


def _json_escape_utf8(s: String) -> String:
    var bytes = s.as_bytes()
    var n = len(bytes)
    var res = String()
    var chunk_start = 0

    for i in range(n):
        var b = bytes[i]
        var esc = String()
        if b == 34:  # '"'
            esc = '\\"'
        elif b == 92:  # '\'
            esc = "\\\\"
        elif b == 8:  # '\b'
            esc = "\\b"
        elif b == 12:  # '\f'
            esc = "\\f"
        elif b == 10:  # '\n'
            esc = "\\n"
        elif b == 13:  # '\r'
            esc = "\\r"
        elif b == 9:  # '\t'
            esc = "\\t"
        elif b < 32:
            esc = "\\u00" + _hex_nibble(Int(b) // 16) + _hex_nibble(Int(b) % 16)

        if esc != "":
            if chunk_start < i:
                res += String(
                    StringSlice(unsafe_from_utf8=bytes[chunk_start:i])
                )
            res += esc
            chunk_start = i + 1

    if chunk_start < n:
        res += String(StringSlice(unsafe_from_utf8=bytes[chunk_start:n]))
    return res^


def _json_str(s: String) -> String:
    return '"' + _json_escape_utf8(s) + '"'


def _yaml_needs_quotes(s: String) -> Bool:
    var bytes = s.as_bytes()
    var n = len(bytes)
    if n == 0:
        return True
    if bytes[0] == 32 or bytes[n - 1] == 32:
        return True
    var first = bytes[0]
    if (
        (first >= 48 and first <= 57)
        or first == 45
        or first == 43
        or first == 46
        or first == 126
    ):
        return True

    var lower = s.lower()
    if (
        lower == "true"
        or lower == "false"
        or lower == "null"
        or lower == "yes"
        or lower == "no"
        or lower == "on"
        or lower == "off"
    ):
        return True

    for i in range(n):
        var b = bytes[i]
        if (
            b < 32
            or b == 58  # :
            or b == 35  # #
            or b == 123  # {
            or b == 125  # }
            or b == 91  # [
            or b == 93  # ]
            or b == 44  # ,
            or b == 38  # &
            or b == 42  # *
            or b == 63  # ?
            or b == 124  # |
            or b == 60  # <
            or b == 62  # >
            or b == 61  # =
            or b == 33  # !
            or b == 37  # %
            or b == 64  # @
            or b == 96  # `
            or b == 34  # "
            or b == 39  # '
            or b == 92  # \
        ):
            return True
    return False


def _yaml_scalar(s: String) -> String:
    if _yaml_needs_quotes(s):
        return '"' + _json_escape_utf8(s) + '"'
    return s.copy()


def _split_whitespace(s: String) -> List[String]:
    var result = List[String]()
    var bytes = s.as_bytes()
    var n = len(bytes)
    var i = 0
    while i < n:
        while i < n and (bytes[i] == 32 or bytes[i] == 9):
            i += 1
        var start = i
        while i < n and bytes[i] != 32 and bytes[i] != 9:
            i += 1
        if start < i:
            result.append(String(StringSlice(unsafe_from_utf8=bytes[start:i])))
    return result^


def _default_status_description(status: String) -> String:
    if status == "200":
        return "Successful Response"
    if status == "201":
        return "Created"
    if status == "202":
        return "Accepted"
    if status == "204":
        return "No Content"
    if status == "400":
        return "Bad Request"
    if status == "401":
        return "Unauthorized"
    if status == "403":
        return "Forbidden"
    if status == "404":
        return "Not Found"
    if status == "409":
        return "Conflict"
    if status == "422":
        return "Validation Error"
    if status == "500":
        return "Internal Server Error"
    return "Response"


def _parse_openapi_path(raw_path: String) -> ParsedPath:
    var bytes = raw_path.as_bytes()
    var n = len(bytes)
    var out_path = String()
    var params = List[String]()
    var i = 0

    while i < n:
        if bytes[i] == 47:  # '/'
            out_path += "/"
            i += 1
            continue
        var start = i
        while i < n and bytes[i] != 47:
            i += 1
        var seg = String(StringSlice(unsafe_from_utf8=bytes[start:i]))
        var seg_bytes = seg.as_bytes()
        if len(seg_bytes) > 0 and (seg_bytes[0] == 58 or seg_bytes[0] == 42):
            var pname = _utf8_slice(seg, 1, len(seg_bytes))
            if pname == "":
                pname = "wildcard"
            out_path += "{" + pname + "}"
            params.append(pname)
        else:
            out_path += seg

    if out_path == "":
        out_path = "/"
    return ParsedPath(out_path, params^)


def _extract_generic_inner(
    type_str: String, prefix: String
) -> Optional[String]:
    var t = _trim_utf8(type_str)
    var bytes = t.as_bytes()
    var plen = len(prefix.as_bytes())
    if (
        t.startswith(prefix)
        and len(bytes) > plen
        and bytes[len(bytes) - 1] == 93
    ):
        return Optional[String](
            _trim_utf8(_utf8_slice(t, plen, len(bytes) - 1))
        )
    return None


def _is_optional_type(type_str: String) -> Bool:
    return _extract_generic_inner(type_str, "Optional[") is not None


def _clean_custom_type_name(type_str: String) -> String:
    var t = _trim_utf8(type_str)
    var gen = t.find("[")
    if gen != -1:
        t = _trim_utf8(_utf8_slice(t, 0, gen))
    var dot = t.rfind(".")
    if dot != -1:
        t = _trim_utf8(_utf8_slice(t, dot + 1, len(t.as_bytes())))
    return t^


def _is_primitive_mojo_type(type_str: String) -> Bool:
    var t = _trim_utf8(type_str)
    return (
        t == "String"
        or t == "StaticString"
        or t == "StringSlice"
        or t == "Int"
        or t == "Int64"
        or t == "UInt64"
        or t == "Int32"
        or t == "UInt32"
        or t == "Int16"
        or t == "UInt16"
        or t == "Int8"
        or t == "UInt8"
        or t == "Float64"
        or t == "Float32"
        or t == "Float16"
        or t == "Bool"
    )


def _list_contains(items: List[String], target: String) -> Bool:
    for i in range(len(items)):
        if items[i] == target:
            return True
    return False


def _collect_referenced_structs(
    type_str: String, mut out_names: List[String]
) raises:
    var t = _trim_utf8(type_str)
    if t == "" or _is_primitive_mojo_type(t):
        return

    var opt_inner = _extract_generic_inner(t, "Optional[")
    if opt_inner:
        _collect_referenced_structs(opt_inner.value(), out_names)
        return

    var list_inner = _extract_generic_inner(t, "List[")
    if list_inner:
        _collect_referenced_structs(list_inner.value(), out_names)
        return

    var dict_inner = _extract_generic_inner(t, "Dict[")
    if dict_inner:
        var args = split_top_level_arguments(dict_inner.value())
        if len(args) >= 2:
            _collect_referenced_structs(args[1], out_names)
        return

    var clean = _clean_custom_type_name(t)
    if (
        clean != ""
        and not _is_primitive_mojo_type(clean)
        and not _list_contains(out_names, clean)
    ):
        out_names.append(clean)


def _mojo_type_to_json_schema(type_str: String) raises -> String:
    var t = _trim_utf8(type_str)

    if t == "String" or t == "StaticString" or t == "StringSlice":
        return '{"type": "string"}'
    if t == "Int" or t == "Int64" or t == "UInt64":
        return '{"type": "integer", "format": "int64"}'
    if (
        t == "Int32"
        or t == "UInt32"
        or t == "Int16"
        or t == "UInt16"
        or t == "Int8"
        or t == "UInt8"
    ):
        return '{"type": "integer", "format": "int32"}'
    if t == "Float64" or t == "Float32" or t == "Float16":
        return '{"type": "number"}'
    if t == "Bool":
        return '{"type": "boolean"}'

    var opt_inner = _extract_generic_inner(t, "Optional[")
    if opt_inner:
        return (
            '{"anyOf": ['
            + _mojo_type_to_json_schema(opt_inner.value())
            + ', {"type": "null"}]}'
        )

    var list_inner = _extract_generic_inner(t, "List[")
    if list_inner:
        return (
            '{"type": "array", "items": '
            + _mojo_type_to_json_schema(list_inner.value())
            + "}"
        )

    var dict_inner = _extract_generic_inner(t, "Dict[")
    if dict_inner:
        var args = split_top_level_arguments(dict_inner.value())
        if len(args) >= 2:
            return (
                '{"type": "object", "additionalProperties": '
                + _mojo_type_to_json_schema(args[1])
                + "}"
            )
        return '{"type": "object"}'

    var clean = _clean_custom_type_name(t)
    if clean == "":
        return '{"type": "string"}'
    return '{"$ref": "#/components/schemas/' + _json_escape_utf8(clean) + '"}'


def _mojo_type_to_yaml_schema(type_str: String, indent: Int) raises -> String:
    var t = _trim_utf8(type_str)
    var pad = _repeat_spaces(indent)

    if t == "String" or t == "StaticString" or t == "StringSlice":
        return pad + "type: string\n"
    if t == "Int" or t == "Int64" or t == "UInt64":
        return pad + "type: integer\n" + pad + "format: int64\n"
    if (
        t == "Int32"
        or t == "UInt32"
        or t == "Int16"
        or t == "UInt16"
        or t == "Int8"
        or t == "UInt8"
    ):
        return pad + "type: integer\n" + pad + "format: int32\n"
    if t == "Float64" or t == "Float32" or t == "Float16":
        return pad + "type: number\n"
    if t == "Bool":
        return pad + "type: boolean\n"

    var opt_inner = _extract_generic_inner(t, "Optional[")
    if opt_inner:
        var out = pad + "anyOf:\n"
        out += pad + "  -\n"
        out += _mojo_type_to_yaml_schema(opt_inner.value(), indent + 4)
        out += pad + "  -\n"
        out += pad + '    type: "null"\n'
        return out^

    var list_inner = _extract_generic_inner(t, "List[")
    if list_inner:
        var out = pad + "type: array\n"
        out += pad + "items:\n"
        out += _mojo_type_to_yaml_schema(list_inner.value(), indent + 2)
        return out^

    var dict_inner = _extract_generic_inner(t, "Dict[")
    if dict_inner:
        var args = split_top_level_arguments(dict_inner.value())
        if len(args) >= 2:
            var out = pad + "type: object\n"
            out += pad + "additionalProperties:\n"
            out += _mojo_type_to_yaml_schema(args[1], indent + 2)
            return out^
        return pad + "type: object\n"

    var clean = _clean_custom_type_name(t)
    if clean == "":
        return pad + "type: string\n"
    return (
        pad + '$ref: "#/components/schemas/' + _json_escape_utf8(clean) + '"\n'
    )


def _strip_source_comment_utf8(line: String) -> String:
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
            return _utf8_slice(line, 0, i)
    return line.copy()


def extract_structs_from_code(code: String) -> Dict[String, StructDef]:
    var structs = Dict[String, StructDef]()
    var lines = List[String]()
    for span in code.split("\n"):
        lines.append(String(span))

    var n = len(lines)
    var i = 0
    while i < n:
        var raw = lines[i]
        var no_comment = _strip_source_comment_utf8(raw)
        var trimmed = _trim_utf8(no_comment)

        if not trimmed.startswith("struct "):
            i += 1
            continue

        var struct_indent = _leading_indent(raw)
        var header = trimmed
        var balance = parenthesis_balance(trimmed)
        while balance > 0 and i + 1 < n:
            i += 1
            var next_part = _trim_utf8(_strip_source_comment_utf8(lines[i]))
            header += " " + next_part
            balance += parenthesis_balance(next_part)

        var header_bytes = header.as_bytes()
        var name_end = len(header_bytes)
        var p1 = header.find("(")
        var p2 = header.find("[")
        var p3 = header.find(":")
        if p1 != -1 and p1 < name_end:
            name_end = p1
        if p2 != -1 and p2 < name_end:
            name_end = p2
        if p3 != -1 and p3 < name_end:
            name_end = p3

        var struct_name = _trim_utf8(_utf8_slice(header, 7, name_end))
        var fields = List[StructField]()
        var member_indent = -1
        var in_docstring = False

        i += 1
        while i < n:
            var line = lines[i]
            var line_trim = _trim_utf8(line)
            if line_trim == "" or line_trim.startswith("#"):
                i += 1
                continue

            var indent = _leading_indent(line)
            if indent <= struct_indent and not in_docstring:
                break

            if in_docstring:
                if '"""' in line_trim:
                    in_docstring = False
                i += 1
                continue

            if line_trim.startswith('"""'):
                var rest = _utf8_slice(line_trim, 3, len(line_trim.as_bytes()))
                if '"""' not in rest:
                    in_docstring = True
                i += 1
                continue

            if member_indent == -1:
                member_indent = indent

            if indent == member_indent:
                var field_line = _trim_utf8(_strip_source_comment_utf8(line))
                if field_line.startswith("var "):
                    var body = _trim_utf8(
                        _utf8_slice(field_line, 4, len(field_line.as_bytes()))
                    )
                    var colon = find_top_level_byte(body, 58)
                    if colon != -1:
                        var fname = _trim_utf8(_utf8_slice(body, 0, colon))
                        var after = _utf8_slice(
                            body, colon + 1, len(body.as_bytes())
                        )
                        var eq = find_top_level_byte(after, 61)
                        var has_default = eq != -1
                        var ftype = _trim_utf8(
                            _utf8_slice(after, 0, eq) if has_default else after
                        )
                        if fname != "" and ftype != "":
                            var is_req = (
                                not has_default
                            ) and not _is_optional_type(ftype)
                            fields.append(StructField(fname, ftype, is_req))

            i += 1

        if struct_name != "":
            structs[struct_name] = StructDef(struct_name, fields^)

    return structs^


def find_struct_in_file(
    mut ctx: ResolveContext,
    file_path: String,
    struct_name: String,
) raises -> Optional[ResolvedStruct]:
    if ctx.visited.get(file_path, False):
        return None
    ctx.visited[file_path] = True

    var code_opt = ctx.read_cached(file_path)
    if code_opt is None:
        return None
    var code = code_opt.value()

    var local_structs = extract_structs_from_code(code)
    var found_local = local_structs.get(struct_name)
    if found_local:
        return Optional[ResolvedStruct](
            ResolvedStruct(found_local.value().copy(), file_path)
        )

    var base_dir = ""
    var slash_pos = file_path.rfind("/")
    if slash_pos != -1:
        base_dir = _utf8_slice(file_path, 0, slash_pos + 1)

    var imports = parse_imports(code)
    for imp_idx in range(len(imports)):
        ref imp = imports[imp_idx]
        var matching_orig = ""
        for i in range(len(imp.symbols)):
            if imp.aliases[i] == struct_name or imp.symbols[i] == struct_name:
                matching_orig = imp.symbols[i]
                break
            if imp.symbols[i] == "*":
                matching_orig = struct_name
                break

        if matching_orig == "":
            continue

        var imported_path_opt = resolve_import_path(imp, base_dir)
        if imported_path_opt is None:
            continue

        var res = find_struct_in_file(
            ctx, imported_path_opt.value(), matching_orig
        )
        if res:
            return res^

    return None


def _parse_response_directive(raw: String) -> Optional[OpenAPIResponse]:
    var text = _trim_utf8(raw)
    if text == "":
        return None

    var description = String()
    var head = text
    var first_quote = text.find('"')
    if first_quote != -1:
        var last_quote = text.rfind('"')
        if last_quote > first_quote:
            description = _utf8_slice(text, first_quote + 1, last_quote)
            head = _trim_utf8(_utf8_slice(text, 0, first_quote))

    var tokens = _split_whitespace(head)
    if len(tokens) == 0:
        return None

    var status = tokens[0]
    var schema_type = String()
    if len(tokens) >= 2:
        schema_type = tokens[1]

    if description == "":
        description = _default_status_description(status)

    return Optional[OpenAPIResponse](
        OpenAPIResponse(status, schema_type, description)
    )


def extract_handler_docs(code: String) -> Dict[String, HandlerDoc]:
    var docs = Dict[String, HandlerDoc]()
    var lines = List[String]()
    for span in code.split("\n"):
        lines.append(String(span))

    var n = len(lines)
    var pending_comments = List[String]()
    var i = 0

    while i < n:
        var raw = lines[i]
        var trimmed = _trim_utf8(raw)

        if trimmed == "":
            pending_comments = List[String]()
            i += 1
            continue

        if trimmed.startswith("#"):
            pending_comments.append(trimmed)
            i += 1
            continue

        if trimmed.startswith("@"):
            i += 1
            continue

        var no_comment = _trim_utf8(_strip_source_comment_utf8(raw))
        if not no_comment.startswith("def "):
            pending_comments = List[String]()
            i += 1
            continue

        var def_indent = _leading_indent(raw)
        var signature = no_comment
        var balance = parenthesis_balance(no_comment)
        while ("(" not in signature or balance > 0) and i + 1 < n:
            i += 1
            var next_part = _trim_utf8(_strip_source_comment_utf8(lines[i]))
            signature += " " + next_part
            balance += parenthesis_balance(next_part)

        var open_paren = signature.find("(")
        var handler_name = String()
        if open_paren > 4:
            handler_name = _trim_utf8(_utf8_slice(signature, 4, open_paren))
            var gen = handler_name.find("[")
            if gen != -1:
                handler_name = _trim_utf8(_utf8_slice(handler_name, 0, gen))

        var doc = HandlerDoc()
        for c_idx in range(len(pending_comments)):
            var c_line = _trim_utf8(
                _utf8_slice(
                    pending_comments[c_idx],
                    1,
                    len(pending_comments[c_idx].as_bytes()),
                )
            )
            if c_line.startswith("@tag "):
                var tag = _trim_utf8(
                    _utf8_slice(c_line, 5, len(c_line.as_bytes()))
                )
                if tag != "" and not _list_contains(doc.tags, tag):
                    doc.tags.append(tag)
            elif c_line.startswith("@summary "):
                doc.summary = _trim_utf8(
                    _utf8_slice(c_line, 9, len(c_line.as_bytes()))
                )
            elif c_line.startswith("@description "):
                var d = _trim_utf8(
                    _utf8_slice(c_line, 13, len(c_line.as_bytes()))
                )
                if doc.description == "":
                    doc.description = d
                else:
                    doc.description += "\n" + d
            elif c_line == "@deprecated":
                doc.deprecated = True
            elif c_line.startswith("@response "):
                var resp_opt = _parse_response_directive(
                    _utf8_slice(c_line, 10, len(c_line.as_bytes()))
                )
                if resp_opt:
                    doc.responses.append(resp_opt.take())

        pending_comments = List[String]()

        var j = i + 1
        while j < n and _trim_utf8(lines[j]) == "":
            j += 1
        if j < n and _leading_indent(lines[j]) > def_indent:
            var first_body = _trim_utf8(lines[j])
            if first_body.startswith('"""'):
                var doc_lines = List[String]()
                var after_open = _utf8_slice(
                    first_body, 3, len(first_body.as_bytes())
                )
                var close_same = after_open.find('"""')
                if close_same != -1:
                    var one_line = _trim_utf8(
                        _utf8_slice(after_open, 0, close_same)
                    )
                    if one_line != "":
                        doc_lines.append(one_line)
                else:
                    var first_clean = _trim_utf8(after_open)
                    if first_clean != "":
                        doc_lines.append(first_clean)
                    j += 1
                    while j < n:
                        var dl = _trim_utf8(lines[j])
                        var close_pos = dl.find('"""')
                        if close_pos != -1:
                            var tail = _trim_utf8(_utf8_slice(dl, 0, close_pos))
                            if tail != "":
                                doc_lines.append(tail)
                            break
                        doc_lines.append(dl)
                        j += 1

                if len(doc_lines) > 0:
                    if doc.summary == "":
                        doc.summary = doc_lines[0]
                    if len(doc_lines) > 1:
                        var extra_desc = String()
                        for k in range(1, len(doc_lines)):
                            if doc_lines[k] == "" and extra_desc == "":
                                continue
                            if extra_desc != "":
                                extra_desc += "\n"
                            extra_desc += doc_lines[k]
                        var cleaned_desc = _trim_utf8(extra_desc)
                        if cleaned_desc != "":
                            if doc.description == "":
                                doc.description = cleaned_desc
                            else:
                                doc.description += "\n" + cleaned_desc

        if handler_name != "":
            docs[handler_name] = doc^

        i += 1

    return docs^


def find_handler_doc_in_file(
    mut ctx: ResolveContext,
    file_path: String,
    handler: String,
) raises -> Optional[HandlerDoc]:
    if ctx.visited.get(file_path, False):
        return None
    ctx.visited[file_path] = True

    var code_opt = ctx.read_cached(file_path)
    if code_opt is None:
        return None
    var code = code_opt.value()

    var local_docs = extract_handler_docs(code)
    var found = local_docs.get(handler)
    if found:
        return Optional[HandlerDoc](found.value().copy())

    var base_dir = ""
    var slash_pos = file_path.rfind("/")
    if slash_pos != -1:
        base_dir = _utf8_slice(file_path, 0, slash_pos + 1)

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

        var res = find_handler_doc_in_file(
            ctx, imported_path_opt.value(), matching_orig
        )
        if res:
            return res^

    return None


def _resolve_schemas_recursive(
    mut ctx: ResolveContext,
    start_file: String,
    type_str: String,
    mut schemas: Dict[String, StructDef],
    mut schema_order: List[String],
    mut tried: Dict[String, Bool],
) raises:
    var refs = List[String]()
    _collect_referenced_structs(type_str, refs)

    for i in range(len(refs)):
        var sname = refs[i]
        if tried.get(sname, False):
            continue
        tried[sname] = True

        ctx.visited = Dict[String, Bool]()
        var resolved_opt = find_struct_in_file(ctx, start_file, sname)
        if not resolved_opt:
            continue

        var resolved = resolved_opt.take()
        var struct_def = resolved.schema.copy()
        var src_file = resolved.source_file
        schemas[sname] = struct_def.copy()
        schema_order.append(sname)

        for f_idx in range(len(struct_def.fields)):
            _resolve_schemas_recursive(
                ctx,
                src_file,
                struct_def.fields[f_idx].field_type,
                schemas,
                schema_order,
                tried,
            )


def _has_response_status(
    responses: List[OpenAPIResponse], status: String
) -> Bool:
    for i in range(len(responses)):
        if responses[i].status == status:
            return True
    return False


def emit_openapi_json(
    openapi_routes: List[OpenAPIRoute],
    schemas: Dict[String, StructDef],
    schema_order: List[String],
) raises -> String:
    var out = String("{\n")
    out += '  "openapi": "3.1.0",\n'
    out += '  "info": {\n'
    out += '    "title": ' + _json_str(String(OPENAPI_TITLE)) + ",\n"
    out += '    "version": ' + _json_str(String(OPENAPI_VERSION)) + "\n"
    out += "  },\n"
    out += '  "paths": {'

    var unique_paths = List[String]()
    for i in range(len(openapi_routes)):
        var p = openapi_routes[i].openapi_path
        if not _list_contains(unique_paths, p):
            unique_paths.append(p)

    if len(unique_paths) > 0:
        out += "\n"

    for p_idx in range(len(unique_paths)):
        var target_path = unique_paths[p_idx]
        if p_idx > 0:
            out += ",\n"
        out += "    " + _json_str(target_path) + ": {\n"

        var first_method = True
        for r_idx in range(len(openapi_routes)):
            ref route = openapi_routes[r_idx]
            if route.openapi_path != target_path:
                continue

            if not first_method:
                out += ",\n"
            first_method = False

            out += "      " + _json_str(route.method.lower()) + ": {\n"
            out += '        "operationId": ' + _json_str(route.handler)

            if route.doc.summary != "":
                out += ',\n        "summary": ' + _json_str(route.doc.summary)
            if route.doc.description != "":
                out += ',\n        "description": ' + _json_str(
                    route.doc.description
                )
            if len(route.doc.tags) > 0:
                out += ',\n        "tags": ['
                for t_idx in range(len(route.doc.tags)):
                    if t_idx > 0:
                        out += ", "
                    out += _json_str(route.doc.tags[t_idx])
                out += "]"
            if route.doc.deprecated:
                out += ',\n        "deprecated": true'

            var has_query_dto = route.method == "GET" and route.dto_type != ""
            var query_fields = List[StructField]()
            if has_query_dto:
                var dto_clean = _clean_custom_type_name(route.dto_type)
                var dto_opt = schemas.get(dto_clean)
                if dto_opt:
                    query_fields = dto_opt.value().fields.copy()

            if len(route.path_params) > 0 or len(query_fields) > 0:
                out += ',\n        "parameters": [\n'
                var first_param = True
                for pp_idx in range(len(route.path_params)):
                    if not first_param:
                        out += ",\n"
                    first_param = False
                    out += "          {\n"
                    out += (
                        '            "name": '
                        + _json_str(route.path_params[pp_idx])
                        + ",\n"
                    )
                    out += '            "in": "path",\n'
                    out += '            "required": true,\n'
                    out += '            "schema": {"type": "string"}\n'
                    out += "          }"

                for qf_idx in range(len(query_fields)):
                    ref qf = query_fields[qf_idx]
                    if not first_param:
                        out += ",\n"
                    first_param = False
                    out += "          {\n"
                    out += '            "name": ' + _json_str(qf.name) + ",\n"
                    out += '            "in": "query",\n'
                    out += (
                        '            "required": '
                        + ("true" if qf.required else "false")
                        + ",\n"
                    )
                    out += (
                        '            "schema": '
                        + _mojo_type_to_json_schema(qf.field_type)
                        + "\n"
                    )
                    out += "          }"
                out += "\n        ]"

            if route.is_upload:
                out += ',\n        "requestBody": {\n'
                out += '          "required": true,\n'
                out += '          "content": {\n'
                out += '            "multipart/form-data": {\n'
                out += '              "schema": {\n'
                out += '                "type": "object",\n'
                out += '                "properties": {\n'
                out += (
                    '                  "file": {"type": "string", "format":'
                    ' "binary"}\n'
                )
                out += "                }\n"
                out += "              }\n"
                out += "            }\n"
                out += "          }\n"
                out += "        }"
            elif route.method != "GET" and route.dto_type != "":
                out += ',\n        "requestBody": {\n'
                out += '          "required": true,\n'
                out += '          "content": {\n'
                out += '            "application/json": {\n'
                out += (
                    '              "schema": '
                    + _mojo_type_to_json_schema(route.dto_type)
                    + "\n"
                )
                out += "            }\n"
                out += "          }\n"
                out += "        }"

            out += ',\n        "responses": {\n'
            if len(route.doc.responses) == 0:
                out += '          "200": {\n'
                out += '            "description": "Successful Response"\n'
                out += "          }"
            else:
                for resp_idx in range(len(route.doc.responses)):
                    ref r = route.doc.responses[resp_idx]
                    if resp_idx > 0:
                        out += ",\n"
                    out += "          " + _json_str(r.status) + ": {\n"
                    if r.schema_type != "":
                        out += ',\n            "content": {\n'
                        out += '              "application/json": {\n'
                        out += (
                            '                "schema": '
                            + _mojo_type_to_json_schema(r.schema_type)
                            + "\n"
                        )
                        out += "              }\n"
                        out += "            }\n"
                    else:
                        out += "\n"
                    out += "          }"

            if route.dto_type != "" and not _has_response_status(
                route.doc.responses, "400"
            ):
                out += ',\n          "400": {\n'
                out += (
                    '            "description": '
                    + _json_str(
                        "Invalid query parameters" if route.method
                        == "GET" else "Invalid JSON body"
                    )
                    + "\n"
                )
                out += "          }"

            out += "\n        }\n"
            out += "      }"

        out += "\n    }"

    if len(unique_paths) > 0:
        out += "\n  }"
    else:
        out += "}"

    if len(schema_order) > 0:
        out += ',\n  "components": {\n'
        out += '    "schemas": {\n'
        for s_idx in range(len(schema_order)):
            var sname = schema_order[s_idx]
            var sopt = schemas.get(sname)
            if not sopt:
                continue
            ref sdef = sopt.value()
            if s_idx > 0:
                out += ",\n"
            out += "      " + _json_str(sname) + ": {\n"
            out += '        "type": "object",\n'
            out += '        "properties": {'
            if len(sdef.fields) > 0:
                out += "\n"
            var req_fields = List[String]()
            for f_idx in range(len(sdef.fields)):
                ref f = sdef.fields[f_idx]
                if f_idx > 0:
                    out += ",\n"
                out += (
                    "          "
                    + _json_str(f.name)
                    + ": "
                    + _mojo_type_to_json_schema(f.field_type)
                )
                if f.required:
                    req_fields.append(f.name)
            if len(sdef.fields) > 0:
                out += "\n        }"
            else:
                out += "}"
            if len(req_fields) > 0:
                out += ',\n        "required": ['
                for rq_idx in range(len(req_fields)):
                    if rq_idx > 0:
                        out += ", "
                    out += _json_str(req_fields[rq_idx])
                out += "]"
            out += "\n      }"
        out += "\n    }\n"
        out += "  }\n"
    else:
        out += "\n"

    out += "}\n"
    return out^


def emit_openapi_yaml(
    openapi_routes: List[OpenAPIRoute],
    schemas: Dict[String, StructDef],
    schema_order: List[String],
) raises -> String:
    var out = String('openapi: "3.1.0"\n')
    out += "info:\n"
    out += "  title: " + _yaml_scalar(String(OPENAPI_TITLE)) + "\n"
    out += "  version: " + _yaml_scalar(String(OPENAPI_VERSION)) + "\n"

    var unique_paths = List[String]()
    for i in range(len(openapi_routes)):
        var p = openapi_routes[i].openapi_path
        if not _list_contains(unique_paths, p):
            unique_paths.append(p)

    if len(unique_paths) == 0:
        out += "paths: {}\n"
    else:
        out += "paths:\n"

    for p_idx in range(len(unique_paths)):
        var target_path = unique_paths[p_idx]
        out += "  " + _yaml_scalar(target_path) + ":\n"

        for r_idx in range(len(openapi_routes)):
            ref route = openapi_routes[r_idx]
            if route.openapi_path != target_path:
                continue

            out += "    " + route.method.lower() + ":\n"
            out += "      operationId: " + _yaml_scalar(route.handler) + "\n"

            if route.doc.summary != "":
                out += (
                    "      summary: " + _yaml_scalar(route.doc.summary) + "\n"
                )
            if route.doc.description != "":
                out += (
                    "      description: "
                    + _yaml_scalar(route.doc.description)
                    + "\n"
                )
            if len(route.doc.tags) > 0:
                out += "      tags:\n"
                for t_idx in range(len(route.doc.tags)):
                    out += (
                        "        - "
                        + _yaml_scalar(route.doc.tags[t_idx])
                        + "\n"
                    )
            if route.doc.deprecated:
                out += "      deprecated: true\n"

            var query_fields = List[StructField]()
            if route.method == "GET" and route.dto_type != "":
                var dto_clean = _clean_custom_type_name(route.dto_type)
                var dto_opt = schemas.get(dto_clean)
                if dto_opt:
                    query_fields = dto_opt.value().fields.copy()

            if len(route.path_params) > 0 or len(query_fields) > 0:
                out += "      parameters:\n"
                for pp_idx in range(len(route.path_params)):
                    out += (
                        "        - name: "
                        + _yaml_scalar(route.path_params[pp_idx])
                        + "\n"
                    )
                    out += "          in: path\n"
                    out += "          required: true\n"
                    out += "          schema:\n"
                    out += "            type: string\n"

                for qf_idx in range(len(query_fields)):
                    ref qf = query_fields[qf_idx]
                    out += "        - name: " + _yaml_scalar(qf.name) + "\n"
                    out += "          in: query\n"
                    out += (
                        "          required: "
                        + ("true" if qf.required else "false")
                        + "\n"
                    )
                    out += "          schema:\n"
                    out += _mojo_type_to_yaml_schema(qf.field_type, 12)

            if route.is_upload:
                out += "      requestBody:\n"
                out += "        required: true\n"
                out += "        content:\n"
                out += "          multipart/form-data:\n"
                out += "            schema:\n"
                out += "              type: object\n"
                out += "              properties:\n"
                out += "                file:\n"
                out += "                  type: string\n"
                out += "                  format: binary\n"
            elif route.method != "GET" and route.dto_type != "":
                out += "      requestBody:\n"
                out += "        required: true\n"
                out += "        content:\n"
                out += "          application/json:\n"
                out += "            schema:\n"
                out += _mojo_type_to_yaml_schema(route.dto_type, 14)

            out += "      responses:\n"
            if len(route.doc.responses) == 0:
                out += '        "200":\n'
                out += "          description: Successful Response\n"
            else:
                for resp_idx in range(len(route.doc.responses)):
                    ref r = route.doc.responses[resp_idx]
                    out += "        " + _json_str(r.status) + ":\n"
                    out += (
                        "          description: "
                        + _yaml_scalar(r.description)
                        + "\n"
                    )
                    if r.schema_type != "":
                        out += "          content:\n"
                        out += "            application/json:\n"
                        out += "              schema:\n"
                        out += _mojo_type_to_yaml_schema(r.schema_type, 16)

            if route.dto_type != "" and not _has_response_status(
                route.doc.responses, "400"
            ):
                out += '        "400":\n'
                out += (
                    "          description: "
                    + _yaml_scalar(
                        "Invalid query parameters" if route.method
                        == "GET" else "Invalid JSON body"
                    )
                    + "\n"
                )

    if len(schema_order) > 0:
        out += "components:\n"
        out += "  schemas:\n"
        for s_idx in range(len(schema_order)):
            var sname = schema_order[s_idx]
            var sopt = schemas.get(sname)
            if not sopt:
                continue
            ref sdef = sopt.value()
            out += "    " + _yaml_scalar(sname) + ":\n"
            out += "      type: object\n"
            if len(sdef.fields) == 0:
                out += "      properties: {}\n"
            else:
                out += "      properties:\n"
                var req_fields = List[String]()
                for f_idx in range(len(sdef.fields)):
                    ref f = sdef.fields[f_idx]
                    out += "        " + _yaml_scalar(f.name) + ":\n"
                    out += _mojo_type_to_yaml_schema(f.field_type, 10)
                    if f.required:
                        req_fields.append(f.name)
                if len(req_fields) > 0:
                    out += "      required:\n"
                    for rq_idx in range(len(req_fields)):
                        out += (
                            "        - "
                            + _yaml_scalar(req_fields[rq_idx])
                            + "\n"
                        )

    return out^


def build_openapi_specs(
    mut ctx: ResolveContext,
    user_file: String,
    routes: Dict[String, String],
    handler_dtos: Dict[String, String],
) raises -> Tuple[String, String]:
    var openapi_routes = List[OpenAPIRoute]()
    var schemas = Dict[String, StructDef]()
    var schema_order = List[String]()
    var tried_structs = Dict[String, Bool]()

    for orig_key in routes.keys():
        var key = orig_key
        var is_upload = key.startswith("UPLOAD:")
        if is_upload:
            key = _utf8_slice(key, 7, len(key.as_bytes()))

        var colon = key.find(":")
        if colon == -1:
            continue
        var method = _utf8_slice(key, 0, colon)
        var raw_path = _utf8_slice(key, colon + 1, len(key.as_bytes()))
        var handler = routes.get(orig_key, "")
        if handler == "":
            continue

        var parsed = _parse_openapi_path(raw_path)
        var dto_type = handler_dtos.get(handler, "")

        ctx.visited = Dict[String, Bool]()
        var doc_opt = find_handler_doc_in_file(ctx, user_file, handler)
        var doc = doc_opt.take() if doc_opt else HandlerDoc()

        if dto_type != "":
            _resolve_schemas_recursive(
                ctx,
                user_file,
                dto_type,
                schemas,
                schema_order,
                tried_structs,
            )

        for r_idx in range(len(doc.responses)):
            if doc.responses[r_idx].schema_type != "":
                _resolve_schemas_recursive(
                    ctx,
                    user_file,
                    doc.responses[r_idx].schema_type,
                    schemas,
                    schema_order,
                    tried_structs,
                )

        openapi_routes.append(
            OpenAPIRoute(
                method=method,
                raw_path=raw_path,
                openapi_path=parsed.openapi_path,
                path_params=parsed.params.copy(),
                handler=handler,
                dto_type=dto_type,
                is_upload=is_upload,
                doc=doc^,
            )
        )

    var json_spec = emit_openapi_json(openapi_routes, schemas, schema_order)
    var yaml_spec = emit_openapi_yaml(openapi_routes, schemas, schema_order)
    return (json_spec^, yaml_spec^)


def generate_openapi_handlers_code(openapi_json: String) -> String:
    var docs_html = (
        '<!doctype html>\n<html lang="en">\n<head>\n  <meta charset="utf-8"'
        ' />\n  <meta name="viewport" content="width=device-width,'
        ' initial-scale=1" />\n  <title>'
        + String(OPENAPI_TITLE)
        + " - Docs</title>\n"
        "</head>\n"
        "<body>\n"
        '  <div id="app"></div>\n'
        '  <script type="module">\n'
        "    import { createApiReference } from"
        " 'https://cdn.jsdelivr.net/npm/@scalar/api-reference/esm.js'\n"
        "    createApiReference('#app', {\n"
        "      url: '/openapi.json',\n"
        "    })\n"
        "  </script>\n"
        "</body>\n"
        "</html>\n"
    )

    #     var docs_html = (
    #    "<!DOCTYPE html>\n"
    #    '<html lang="en">\n'
    #    "<head>\n"
    #    '  <meta charset="UTF-8" />\n'
    #    "  <title>"
    #    + String(OPENAPI_TITLE)
    #    + " - Docs</title>\n"
    #    '  <link rel="stylesheet"'
    #    ' href="https://unpkg.com/swagger-ui-dist@5/swagger-ui.css" />\n'
    #    "</head>\n"
    #    "<body>\n"
    #    '  <div id="swagger-ui"></div>\n'
    #    '  <script src="https://unpkg.com/swagger-ui-dist@5/swagger-ui-bundle.js"></script>\n'
    #    "  <script>\n"
    #    "    window.onload = function() {\n"
    #    "      SwaggerUIBundle({ url: '/openapi.json', dom_id: '#swagger-ui' });\n"
    #    "    };\n"
    #    "  </script>\n"
    #    "</body>\n"
    #    "</html>\n"
    # )

    var code = (
        'comptime __MOJELLY_OPENAPI_JSON: StaticString = "'
        + _json_escape_utf8(openapi_json)
        + '"\n'
    )
    code += (
        'comptime __MOJELLY_OPENAPI_DOCS_HTML: StaticString = "'
        + _json_escape_utf8(docs_html)
        + '"\n\n'
    )
    code += (
        "def __mojelly_openapi_json(mut req: HTTPRequest) -> HTTPResponse:\n"
    )
    code += "    var resp = HTTPResponse(200, String(__MOJELLY_OPENAPI_JSON))\n"
    code += "    resp.set_json()\n"
    code += "    return resp^\n\n"
    code += (
        "def __mojelly_openapi_docs(mut req: HTTPRequest) -> HTTPResponse:\n"
    )
    code += (
        "    var resp = HTTPResponse(200,"
        " String(__MOJELLY_OPENAPI_DOCS_HTML))\n"
    )
    code += "    resp.set_html()\n"
    code += "    return resp^\n\n"
    return code^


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

    var openapi_handlers_code = String()
    comptime if GENERATE_OPENAPI:
        try:
            var specs = build_openapi_specs(
                ctx, user_file, routes, handler_dtos
            )
            var openapi_json = specs[0]
            var openapi_yaml = specs[1]

            try:
                mkdir("build")
            except:
                pass

            _ = write_generated_file("build/openapi.json", openapi_json)
            _ = write_generated_file("build/openapi.yaml", openapi_yaml)

            comptime if SERVE_OPENAPI_DOCS:
                openapi_handlers_code = generate_openapi_handlers_code(
                    openapi_json
                )
                if "GET:/openapi.json" not in routes:
                    routes["GET:/openapi.json"] = "__mojelly_openapi_json"
                if "GET:/docs" not in routes:
                    routes["GET:/docs"] = "__mojelly_openapi_docs"
        except e:
            print("⚠️ Error generating OpenAPI spec:", e)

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
# THIS FILE WAS GENERATED BY MOJELLY 🍇!
# For cool guys only 😎
# ============================================================

from mojelly.http.request import HTTPRequest, MultipartData, FilePart
from mojelly.http.response import HTTPResponse, get_status_phrase, _has_crlf
JSON_IMPORT_PLACEHOLDER
from mojelly.core.router_handlers import RouterHandlers
from std.memory import Pointer, unsafe_memcpy
from std.memory.alloc import alloc, dealloc, Layout, ThinAllocation
from std.ffi import external_call
from std.time import sleep

# ============================================================
# USER'S CODE
# ============================================================

from USER_FILE import *

# ============================================================
# DTO HANDLER WRAPPERS
# ============================================================

DTO_WRAPPERS_PLACEHOLDER
# ============================================================
# OPENAPI HANDLERS
# ============================================================

OPENAPI_HANDLERS_PLACEHOLDER
# ============================================================
# TYPE'S COMPTIMES
# ============================================================

comptime C_void = Pointer[NoneType, MutUntrackedOrigin]
comptime C_UInt8 = Pointer[UInt8, MutUntrackedOrigin]
comptime C_uv_loop = Pointer[uv_loop_t, MutUntrackedOrigin]
comptime C_uv_tcp = Pointer[uv_tcp_t, MutUntrackedOrigin]

# ============================================================
# STRUCTURES FOR C (must match c_form_field_t / c_file_part_t)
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
# WRAPPERS FOR C-FUNCS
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
# UTILS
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
# COMPILE-TIME ROUTE DISPATCH
# ============================================================

DISPATCH_PLACEHOLDER
# ============================================================
# MULTIPART (FFI-array, no JSON)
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
# EXPORTING FUNC
# ============================================================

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
# MAIN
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
    template = template.replace(
        "OPENAPI_HANDLERS_PLACEHOLDER", openapi_handlers_code
    )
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
