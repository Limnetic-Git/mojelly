#ifndef MOJELLY_WEBSOCKET_H
#define MOJELLY_WEBSOCKET_H

#include <stddef.h>
#include <stdint.h>
#include <uv.h>

#ifdef __cplusplus
extern "C" {
    #endif

    typedef struct ws_conn ws_conn_t;

    /* ================= Жизненный цикл и хуки для bridge.c ================= */

    void ws_init_settings(void);
    void ws_worker_init(int thread_id);
    void ws_worker_destroy(void);
    void ws_worker_close_all(void);
    void ws_sweep_timeouts(uint64_t now_ms);

    /*
     * Возвращает:
     *   1  — успешный HTTP 101 Upgrade, *out_ws заполнен и mojo_ws_open вызван
     *   0  — это НЕ WebSocket Upgrade (например, Upgrade: h2c), обработать как HTTP
     *  -1  — WebSocket Upgrade отклонён (400/401/404/426 уже отправлен и сокет закрывается)
     */
    int ws_try_upgrade(uv_tcp_t *client, uv_close_cb on_uv_close, void *router,
                       uint8_t method_id, const char *url, size_t url_len,
                       const char *headers, size_t headers_len,
                       ws_conn_t **out_ws);

    void ws_on_read(ws_conn_t *ws, uint8_t *data, size_t len);
    void ws_on_close(ws_conn_t *ws);

    /* ================= Публичный FFI для mojelly/websocket.mojo ================= */

    int ws_send_text(ws_conn_t *ws, const char *data, size_t len);
    int ws_send_binary(ws_conn_t *ws, const uint8_t *data, size_t len);
    void ws_close_conn(ws_conn_t *ws, uint16_t code, const char *reason,
                       size_t reason_len);

    uint64_t ws_get_id(const ws_conn_t *ws);
    void ws_set_user_id(ws_conn_t *ws, uint64_t user_id);
    uint64_t ws_get_user_id(const ws_conn_t *ws);
    void ws_set_tag(ws_conn_t *ws, const char *tag, size_t len);
    const char *ws_get_tag(const ws_conn_t *ws, size_t *out_len);

    #ifdef __cplusplus
}
#endif

#endif /* MOJELLY_WEBSOCKET_H */
