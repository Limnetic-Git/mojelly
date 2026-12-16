#!/bin/bash
# Mojelly — лицензия MIT, © 2026 Limnetic (LICENSE).
# Mojolt — лицензия MIT, © 2026 ersh04 (licenses/Mojolt-MIT.txt).
# mojo-websockets — лицензия MIT, © 2024 Manuel Saelices
# (licenses/mojo-websockets-MIT.txt).

set -e

# Добавляем каталог установки pixi в путь поиска.
if [ -d "$HOME/.pixi/bin" ]; then
    export PATH="$HOME/.pixi/bin:$PATH"
fi

GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m' # Сброс цвета

echo -e "${BLUE}=========================================="
echo "🍇 Mojelly Comprehensive Test Suite"
echo -e "==========================================${NC}"
echo ""

run_mojo() {
    if [[ -f /.flatpak-info && -x .pixi/envs/default/bin/mojo ]]; then
        MODULAR_HOME="$PWD/.pixi/envs/default/share/max" PATH="$PWD/.pixi/envs/default/bin:$PATH" mojo "$@"
    elif command -v pixi &> /dev/null; then
        pixi run mojo "$@"
    else
        mojo "$@"
    fi
}

FAILED_TESTS=0

run_unit_test() {
    local test_file="$1"
    local name="$2"
    echo -e "▶ Running ${BLUE}$name${NC} ($test_file)..."
    if run_mojo -I. "$test_file"; then
        echo -e "${GREEN}✔ $name passed${NC}\n"
    else
        echo -e "${RED}✘ $name failed${NC}\n"
        FAILED_TESTS=$((FAILED_TESTS + 1))
    fi
}

# Модульные тесты Mojo
echo -e "${BLUE}--- 1. Mojo Unit Tests ---${NC}"
run_unit_test "tests/test_request.mojo" "HTTPRequest Suite"
run_unit_test "tests/test_response.mojo" "HTTPResponse Suite"
run_unit_test "tests/test_router.mojo" "RouterHandlers Suite"
run_unit_test "tests/test_router_params.mojo" "Router Params Suite"
run_unit_test "tests/test_router_builder.mojo" "RouterBuilder Suite"
run_unit_test "tests/test_query.mojo" "Query String Suite"
run_unit_test "tests/test_generator_helpers.mojo" "Generator Helpers Suite"

# Каждый набор запускает и останавливает собственный сервер.
echo -e "${BLUE}--- 2. End-to-End Server Integration Suite ---${NC}"
if python3 tests/test_e2e_server.py; then
    echo -e "${GREEN}✔ E2E Integration Suite passed${NC}\n"
else
    echo -e "${RED}✘ E2E Integration Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

# Маршрутизация и файлы cookie
echo -e "${BLUE}--- Routing & Cookies Integration Suite ---${NC}"
if python3 tests/test_routing_e2e.py; then
    echo -e "${GREEN}✔ Routing & Cookies Suite passed${NC}\n"
else
    echo -e "${RED}✘ Routing & Cookies Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

# Протокол HTTP
echo -e "${BLUE}--- HTTP Protocol Integration Suite ---${NC}"
if python3 tests/test_protocol_e2e.py; then
    echo -e "${GREEN}✔ HTTP Protocol Suite passed${NC}\n"
else
    echo -e "${RED}✘ HTTP Protocol Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

# Ограничения, тайм-ауты и некорректные запросы
echo -e "${BLUE}--- 3. Limits & Timeouts Integration Suite ---${NC}"
if python3 tests/test_limits_e2e.py; then
    echo -e "${GREEN}✔ Limits & Timeouts Suite passed${NC}\n"
else
    echo -e "${RED}✘ Limits & Timeouts Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

echo -e "${BLUE}--- Multipart Integration Suite ---${NC}"
if python3 tests/test_multipart_e2e.py; then
    echo -e "${GREEN}✔ Multipart Suite passed${NC}\n"
else
    echo -e "${RED}✘ Multipart Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

echo -e "${BLUE}--- Static Files Integration Suite ---${NC}"
if python3 tests/test_static_e2e.py; then
    echo -e "${GREEN}✔ Static Files Suite passed${NC}\n"
else
    echo -e "${RED}✘ Static Files Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

echo -e "${BLUE}--- Redirect Integration Suite ---${NC}"
if python3 tests/test_redirect_e2e.py; then
    echo -e "${GREEN}✔ Redirect Suite passed${NC}\n"
else
    echo -e "${RED}✘ Redirect Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

echo -e "${BLUE}--- WebSocket / Mojolt ---${NC}"
if python3 tests/test_websocket_e2e.py; then
    echo -e "${GREEN}✔ WebSocket Suite passed${NC}\n"
else
    echo -e "${RED}✘ WebSocket Suite failed${NC}\n"
    FAILED_TESTS=$((FAILED_TESTS + 1))
fi

echo -e "${BLUE}=========================================="
if [ $FAILED_TESTS -eq 0 ]; then
    echo -e "${GREEN}🎉 All test suites passed successfully!${NC}"
    echo -e "${BLUE}==========================================${NC}"
    exit 0
else
    echo -e "${RED}❌ $FAILED_TESTS test suite(s) failed.${NC}"
    echo -e "${BLUE}==========================================${NC}"
    exit 1
fi
