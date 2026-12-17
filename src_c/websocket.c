#define _GNU_SOURCE
#include "websocket.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#if defined(__GNUC__) || defined(__clang__)
#define WS_LIKELY(x) __builtin_expect(!!(x), 1)
#define WS_UNLIKELY(x) __builtin_expect(!!(x), 0)
#define WS_WEAK __attribute__((weak))
#else
#define WS_LIKELY(x) (x)
#define WS_UNLIKELY(x) (x)
#define WS_WEAK
#endif

#define WS_OP_CONT 0x0
#define WS_OP_TEXT 0x1
#define WS_OP_BINARY 0x2
#define WS_OP_CLOSE 0x8
#define WS_OP_PING 0x9
#define WS_OP_PONG 0xA

#define WS_WR_POOL_MAX 2048
#define WS_TAG_MAX 128

/* ================= Конфигурация (MOJELLY_WS_*) ================= */

static size_t g_ws_max_message_size = 1UL << 20;   /* 1 MB */
static size_t g_ws_max_backpressure = 256UL << 10; /* 256 KB */
static long g_ws_ping_interval_ms = 30 * 1000;     /* 30s (0 = выкл) */
static long g_ws_pong_timeout_ms = 10 * 1000;      /* 10s */

void ws_init_settings(void) {
  const char *v;
  if ((v = getenv("MOJELLY_WS_MAX_MESSAGE_SIZE")) && atol(v) > 0)
    g_ws_max_message_size = (size_t)atol(v);
  if ((v = getenv("MOJELLY_WS_MAX_BACKPRESSURE")) && atol(v) > 0)
    g_ws_max_backpressure = (size_t)atol(v);
  if ((v = getenv("MOJELLY_WS_PING_INTERVAL")) && atol(v) >= 0)
    g_ws_ping_interval_ms = atol(v) * 1000;
  if ((v = getenv("MOJELLY_WS_PONG_TIMEOUT")) && atol(v) > 0)
    g_ws_pong_timeout_ms = atol(v) * 1000;
}

/* ================= Weak-заглушки FFI (переопределяются в Mojo)
 * ================= */

WS_WEAK int mojo_ws_upgrade(void *router, const char *url, size_t url_len,
                            const char *headers, size_t headers_len,
                            int32_t *out_route_id, char **out_resp,
                            size_t *out_resp_len, int *out_resp_owned) {
  (void)router;
  (void)url;
  (void)url_len;
  (void)headers;
  (void)headers_len;
  if (out_route_id)
    *out_route_id = -1;
  if (out_resp)
    *out_resp = NULL;
  if (out_resp_len)
    *out_resp_len = 0;
  if (out_resp_owned)
    *out_resp_owned = 1;
  return 0;
}

WS_WEAK void mojo_ws_open(void *router, int32_t route_id, ws_conn_t *ws,
                          const char *url, size_t url_len, const char *headers,
                          size_t headers_len) {
  (void)router;
  (void)route_id;
  (void)ws;
  (void)url;
  (void)url_len;
  (void)headers;
  (void)headers_len;
}

WS_WEAK void mojo_ws_message(void *router, int32_t route_id, ws_conn_t *ws,
                             const uint8_t *data, size_t len, int is_text) {
  (void)router;
  (void)route_id;
  (void)ws;
  (void)data;
  (void)len;
  (void)is_text;
}

WS_WEAK void mojo_ws_close(void *router, int32_t route_id, ws_conn_t *ws,
                           uint16_t code) {
  (void)router;
  (void)route_id;
  (void)ws;
  (void)code;
}

/* ================= Встроенный SHA-1 (RFC 3174) + Base64 ================= */

static inline uint32_t sha1_rotl32(uint32_t x, unsigned int n) {
  return (x << n) | (x >> (32U - n));
}

static void sha1_transform(uint32_t h[5], const uint8_t block[64]) {
  uint32_t w[80];
  for (int i = 0; i < 16; i++) {
    w[i] = ((uint32_t)block[i * 4 + 0] << 24) |
           ((uint32_t)block[i * 4 + 1] << 16) |
           ((uint32_t)block[i * 4 + 2] << 8) | ((uint32_t)block[i * 4 + 3]);
  }
  for (int i = 16; i < 80; i++) {
    w[i] = sha1_rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
  }

  uint32_t a = h[0];
  uint32_t b = h[1];
  uint32_t c = h[2];
  uint32_t d = h[3];
  uint32_t e = h[4];

  for (int i = 0; i < 80; i++) {
    uint32_t f, k;
    if (i < 20) {
      f = (b & c) | ((~b) & d);
      k = 0x5A827999U;
    } else if (i < 40) {
      f = b ^ c ^ d;
      k = 0x6ED9EBA1U;
    } else if (i < 60) {
      f = (b & c) | (b & d) | (c & d);
      k = 0x8F1BBCDCU;
    } else {
      f = b ^ c ^ d;
      k = 0xCA62C1D6U;
    }
    uint32_t tmp = sha1_rotl32(a, 5) + f + e + k + w[i];
    e = d;
    d = c;
    c = sha1_rotl32(b, 30);
    b = a;
    a = tmp;
  }

  h[0] += a;
  h[1] += b;
  h[2] += c;
  h[3] += d;
  h[4] += e;
}

static void sha1_compute(const uint8_t *msg, size_t len, uint8_t out[20]) {
  uint32_t h[5] = {0x67452301U, 0xEFCDAB89U, 0x98BADCFEU, 0x10325476U,
                   0xC3D2E1F0U};
  size_t off = 0;
  while (off + 64 <= len) {
    sha1_transform(h, msg + off);
    off += 64;
  }

  uint8_t block[64];
  size_t rem = len - off;
  if (rem > 0)
    memcpy(block, msg + off, rem);
  block[rem] = 0x80;

  if (rem >= 56) {
    memset(block + rem + 1, 0, 64 - (rem + 1));
    sha1_transform(h, block);
    memset(block, 0, 56);
  } else {
    memset(block + rem + 1, 0, 56 - (rem + 1));
  }

  uint64_t bit_len = (uint64_t)len * 8ULL;
  for (int i = 0; i < 8; i++) {
    block[56 + i] = (uint8_t)(bit_len >> (56 - i * 8));
  }
  sha1_transform(h, block);

  for (int i = 0; i < 5; i++) {
    out[i * 4 + 0] = (uint8_t)(h[i] >> 24);
    out[i * 4 + 1] = (uint8_t)(h[i] >> 16);
    out[i * 4 + 2] = (uint8_t)(h[i] >> 8);
    out[i * 4 + 3] = (uint8_t)(h[i]);
  }
}

static void base64_encode_20(const uint8_t in[20], char out[29]) {
  static const char b64[] =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  size_t o = 0;
  for (size_t i = 0; i < 18; i += 3) {
    uint32_t v = ((uint32_t)in[i] << 16) | ((uint32_t)in[i + 1] << 8) |
                 (uint32_t)in[i + 2];
    out[o++] = b64[(v >> 18) & 0x3F];
    out[o++] = b64[(v >> 12) & 0x3F];
    out[o++] = b64[(v >> 6) & 0x3F];
    out[o++] = b64[v & 0x3F];
  }
  uint32_t tail = ((uint32_t)in[18] << 16) | ((uint32_t)in[19] << 8);
  out[o++] = b64[(tail >> 18) & 0x3F];
  out[o++] = b64[(tail >> 12) & 0x3F];
  out[o++] = b64[(tail >> 6) & 0x3F];
  out[o++] = '=';
  out[o] = '\0';
}

/* ================= Потоковый UTF-8 DFA (RFC 3629) ================= */

#define UTF8_ACCEPT 0
#define UTF8_REJECT 1

static const uint8_t g_utf8_class[256] = {
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 00..0f */
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 10..1f */
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 20..2f */
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 30..3f */
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 40..4f */
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 50..5f */
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 60..6f */
    0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, /* 70..7f */
    1,  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, /* 80..8f */
    9,  9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, /* 90..9f */
    7,  7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, /* a0..af */
    7,  7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, /* b0..bf */
    8,  8, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, /* c0..cf */
    2,  2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, /* d0..df */
    10, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 4, 3, 3, /* e0..ef */
    11, 6, 6, 6, 5, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8  /* f0..ff */
};

static const uint8_t g_utf8_trans[9][12] = {
    {0, 1, 2, 3, 5, 8, 7, 1, 1, 1, 4, 6}, /* s0: accept */
    {1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}, /* s1: reject */
    {1, 0, 1, 1, 1, 1, 1, 0, 1, 0, 1, 1}, /* s2: 1 cont */
    {1, 2, 1, 1, 1, 1, 1, 2, 1, 2, 1, 1}, /* s3: 2 cont */
    {1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1}, /* s4: after E0 */
    {1, 2, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1}, /* s5: after ED */
    {1, 1, 1, 1, 1, 1, 1, 3, 1, 3, 1, 1}, /* s6: after F0 */
    {1, 3, 1, 1, 1, 1, 1, 3, 1, 3, 1, 1}, /* s7: after F1..F3 */
    {1, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}  /* s8: after F4 */
};

static inline uint8_t utf8_validate_step(uint8_t state, const uint8_t *buf,
                                         size_t len) {
  for (size_t i = 0; i < len; i++) {
    uint8_t b = buf[i];
    if (WS_LIKELY(state == UTF8_ACCEPT && b < 0x80))
      continue;
    state = g_utf8_trans[state][g_utf8_class[b]];
    if (WS_UNLIKELY(state == UTF8_REJECT))
      return UTF8_REJECT;
  }
  return state;
}

/* ================= Быстрое демаскирование по uint64_t ================= */

static inline void ws_unmask_inplace(uint8_t *buf, size_t len,
                                     const uint8_t mask[4], uint8_t mask_off) {
  size_t i = 0;
  uint8_t rot[4];
  rot[0] = mask[(mask_off + 0) & 3];
  rot[1] = mask[(mask_off + 1) & 3];
  rot[2] = mask[(mask_off + 2) & 3];
  rot[3] = mask[(mask_off + 3) & 3];

  if (len >= 8) {
    uint8_t mask8_bytes[8];
    mask8_bytes[0] = rot[0];
    mask8_bytes[1] = rot[1];
    mask8_bytes[2] = rot[2];
    mask8_bytes[3] = rot[3];
    mask8_bytes[4] = rot[0];
    mask8_bytes[5] = rot[1];
    mask8_bytes[6] = rot[2];
    mask8_bytes[7] = rot[3];
    uint64_t mask8;
    memcpy(&mask8, mask8_bytes, 8);
    for (; i + 8 <= len; i += 8) {
      uint64_t chunk;
      memcpy(&chunk, buf + i, 8);
      chunk ^= mask8;
      memcpy(buf + i, &chunk, 8);
    }
  }
  for (; i < len; i++) {
    buf[i] ^= rot[i & 3];
  }
}

/* ================= Структуры соединения и пул записи ================= */

typedef enum {
  WS_PARSE_HDR0 = 0,
  WS_PARSE_HDR1,
  WS_PARSE_EXT_LEN,
  WS_PARSE_MASK,
  WS_PARSE_PAYLOAD
} ws_parse_state_t;

struct ws_conn {
  uv_tcp_t *client;
  uv_close_cb on_uv_close;
  void *router;
  int32_t route_id;

  uint64_t id;
  uint64_t user_id;
  char tag[WS_TAG_MAX];
  size_t tag_len;

  /* Парсер текущего фрейма */
  ws_parse_state_t parse_state;
  uint8_t frame_fin;
  uint8_t frame_opcode;
  uint8_t ext_len_need;
  uint8_t ext_len_got;
  uint8_t ext_buf[8];
  uint8_t mask_got;
  uint8_t mask_key[4];
  uint8_t mask_off;
  uint64_t frame_len;
  uint64_t frame_read;

  /* Control-фреймы (<= 125 байт, могут приходить внутри фрагментации) */
  uint8_t ctrl_buf[125];

  /* Ленивая сборка фрагментированных / разрезанных по TCP data-сообщений */
  uint8_t frag_opcode;
  uint8_t utf8_state;
  uint8_t *msg_buf;
  size_t msg_len;
  size_t msg_cap;

  /* Статус и heartbeat */
  uint16_t close_code;
  uint8_t opened;
  uint8_t close_sent;
  uint8_t closing;
  uint8_t closed;
  uint8_t awaiting_pong;
  uint64_t last_active_ms;
  uint64_t ping_sent_ms;

  /* Локальный список WS-соединений воркера */
  uint8_t linked;
  struct ws_conn *prev;
  struct ws_conn *next;
};

typedef struct ws_write_req {
  uv_write_t req;
  uv_tcp_t *client;
  uv_close_cb on_uv_close;
  char *data;
  int close_after;
} ws_write_req_t;

static _Thread_local ws_write_req_t *tl_ws_wr_pool = NULL;
static _Thread_local int tl_ws_wr_pool_len = 0;

static _Thread_local ws_conn_t *tl_ws_head = NULL;
static _Thread_local ws_conn_t *tl_ws_tail = NULL;
static _Thread_local int tl_ws_worker_id = 0;
static _Thread_local uint64_t tl_ws_next_seq = 1;

static inline ws_write_req_t *ws_wr_acquire(void) {
  ws_write_req_t *wr = tl_ws_wr_pool;
  if (WS_LIKELY(wr != NULL)) {
    tl_ws_wr_pool = *(ws_write_req_t **)wr;
    tl_ws_wr_pool_len--;
    return wr;
  }
  return (ws_write_req_t *)malloc(sizeof(ws_write_req_t));
}

static inline void ws_wr_release(ws_write_req_t *wr) {
  if (WS_UNLIKELY(tl_ws_wr_pool_len >= WS_WR_POOL_MAX)) {
    free(wr);
    return;
  }
  *(ws_write_req_t **)wr = tl_ws_wr_pool;
  tl_ws_wr_pool = wr;
  tl_ws_wr_pool_len++;
}

static inline void ws_list_link(ws_conn_t *ws) {
  if (ws->linked)
    return;
  ws->prev = tl_ws_tail;
  ws->next = NULL;
  if (tl_ws_tail)
    tl_ws_tail->next = ws;
  else
    tl_ws_head = ws;
  tl_ws_tail = ws;
  ws->linked = 1;
}

static inline void ws_list_unlink(ws_conn_t *ws) {
  if (!ws->linked)
    return;
  if (ws->prev)
    ws->prev->next = ws->next;
  else
    tl_ws_head = ws->next;
  if (ws->next)
    ws->next->prev = ws->prev;
  else
    tl_ws_tail = ws->prev;
  ws->prev = NULL;
  ws->next = NULL;
  ws->linked = 0;
}

void ws_worker_init(int thread_id) {
  tl_ws_worker_id = thread_id;
  tl_ws_head = NULL;
  tl_ws_tail = NULL;
  tl_ws_next_seq = 1;
}

void ws_worker_destroy(void) {
  while (tl_ws_wr_pool != NULL) {
    ws_write_req_t *next = *(ws_write_req_t **)tl_ws_wr_pool;
    free(tl_ws_wr_pool);
    tl_ws_wr_pool = next;
  }
  tl_ws_wr_pool_len = 0;
  tl_ws_head = NULL;
  tl_ws_tail = NULL;
}

/* ================= Низкоуровневая отправка (uv_try_write + fallback)
 * ================= */

static void ws_on_write_cb(uv_write_t *req, int status) {
  ws_write_req_t *wr = (ws_write_req_t *)req;
  free(wr->data);
  uv_tcp_t *client = wr->client;
  uv_close_cb close_cb = wr->on_uv_close;
  int close_after = wr->close_after;
  ws_wr_release(wr);

  if (client == NULL || uv_is_closing((uv_handle_t *)client))
    return;
  if (status != 0 || close_after) {
    uv_close((uv_handle_t *)client, close_cb);
  }
}

static void ws_send_http_and_close(uv_tcp_t *client, uv_close_cb on_uv_close,
                                   const char *data, size_t len) {
  if (client == NULL || uv_is_closing((uv_handle_t *)client))
    return;
  uv_read_stop((uv_stream_t *)client);

  uv_buf_t buf = uv_buf_init((char *)(uintptr_t)data, (unsigned int)len);
  int written = uv_try_write((uv_stream_t *)client, &buf, 1);
  if (WS_LIKELY(written >= 0 && (size_t)written == len)) {
    uv_close((uv_handle_t *)client, on_uv_close);
    return;
  }
  if (written < 0 && written != UV_EAGAIN && written != UV_ENOSYS) {
    uv_close((uv_handle_t *)client, on_uv_close);
    return;
  }

  size_t off = (written > 0) ? (size_t)written : 0;
  size_t rem = len - off;
  char *heap = (char *)malloc(rem);
  ws_write_req_t *wr = ws_wr_acquire();
  if (heap == NULL || wr == NULL) {
    free(heap);
    if (wr)
      ws_wr_release(wr);
    uv_close((uv_handle_t *)client, on_uv_close);
    return;
  }
  memcpy(heap, data + off, rem);
  wr->client = client;
  wr->on_uv_close = on_uv_close;
  wr->data = heap;
  wr->close_after = 1;

  uv_buf_t rbuf = uv_buf_init(heap, (unsigned int)rem);
  if (uv_write(&wr->req, (uv_stream_t *)client, &rbuf, 1, ws_on_write_cb) !=
      0) {
    free(heap);
    ws_wr_release(wr);
    uv_close((uv_handle_t *)client, on_uv_close);
  }
}

static int ws_send_raw_iov(ws_conn_t *ws, const uint8_t *hdr, size_t hdr_len,
                           const uint8_t *payload, size_t payload_len,
                           int close_after, int is_control) {
  if (WS_UNLIKELY(ws == NULL || ws->closed || ws->client == NULL ||
                  uv_is_closing((uv_handle_t *)ws->client))) {
    return -1;
  }

  size_t total = hdr_len + payload_len;
  if (WS_UNLIKELY(!is_control && ws->client->write_queue_size + total >
                                     g_ws_max_backpressure)) {
    ws->closing = 1;
    uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
    return -1;
  }

  size_t written = 0;
  if (WS_LIKELY(ws->client->write_queue_size == 0)) {
    uv_buf_t bufs[2];
    unsigned int nbufs = 1;
    bufs[0] = uv_buf_init((char *)(uintptr_t)hdr, (unsigned int)hdr_len);
    if (payload_len > 0) {
      bufs[1] =
          uv_buf_init((char *)(uintptr_t)payload, (unsigned int)payload_len);
      nbufs = 2;
    }
    int w = uv_try_write((uv_stream_t *)ws->client, bufs, nbufs);
    if (WS_LIKELY(w >= 0 && (size_t)w == total)) {
      if (close_after && !uv_is_closing((uv_handle_t *)ws->client)) {
        uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
      }
      return 0;
    }
    if (WS_UNLIKELY(w < 0 && w != UV_EAGAIN && w != UV_ENOSYS)) {
      ws->closing = 1;
      uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
      return -1;
    }
    if (w > 0)
      written = (size_t)w;
  }

  size_t rem = total - written;
  char *heap = (char *)malloc(rem);
  ws_write_req_t *wr = ws_wr_acquire();
  if (WS_UNLIKELY(heap == NULL || wr == NULL)) {
    free(heap);
    if (wr)
      ws_wr_release(wr);
    ws->closing = 1;
    uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
    return -1;
  }

  if (written < hdr_len) {
    size_t h_rem = hdr_len - written;
    memcpy(heap, hdr + written, h_rem);
    if (payload_len > 0)
      memcpy(heap + h_rem, payload, payload_len);
  } else {
    size_t p_off = written - hdr_len;
    memcpy(heap, payload + p_off, payload_len - p_off);
  }

  wr->client = ws->client;
  wr->on_uv_close = ws->on_uv_close;
  wr->data = heap;
  wr->close_after = close_after;

  uv_buf_t rbuf = uv_buf_init(heap, (unsigned int)rem);
  if (WS_UNLIKELY(uv_write(&wr->req, (uv_stream_t *)ws->client, &rbuf, 1,
                           ws_on_write_cb) != 0)) {
    free(heap);
    ws_wr_release(wr);
    ws->closing = 1;
    uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
    return -1;
  }
  return 0;
}

static int ws_send_frame(ws_conn_t *ws, uint8_t opcode, const uint8_t *payload,
                         size_t payload_len, int close_after) {
  uint8_t hdr[10];
  size_t hdr_len;
  hdr[0] = (uint8_t)(0x80U | (opcode & 0x0FU));
  if (payload_len <= 125) {
    hdr[1] = (uint8_t)payload_len;
    hdr_len = 2;
  } else if (payload_len <= 65535) {
    hdr[1] = 126;
    hdr[2] = (uint8_t)(payload_len >> 8);
    hdr[3] = (uint8_t)(payload_len & 0xFF);
    hdr_len = 4;
  } else {
    uint64_t l64 = (uint64_t)payload_len;
    hdr[1] = 127;
    for (int i = 0; i < 8; i++) {
      hdr[2 + i] = (uint8_t)(l64 >> (56 - i * 8));
    }
    hdr_len = 10;
  }
  int is_ctrl = (opcode & 0x08) != 0;
  return ws_send_raw_iov(ws, hdr, hdr_len, payload, payload_len, close_after,
                         is_ctrl);
}

static void ws_send_close_internal(ws_conn_t *ws, uint16_t code,
                                   const char *reason, size_t reason_len,
                                   int close_after) {
  if (ws == NULL || ws->closed)
    return;
  if (ws->close_sent) {
    if (close_after && ws->client != NULL &&
        !uv_is_closing((uv_handle_t *)ws->client)) {
      uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
    }
    return;
  }
  ws->close_sent = 1;
  ws->closing = 1;

  uint8_t buf[125];
  size_t n = 0;
  if (code != 0) {
    buf[0] = (uint8_t)(code >> 8);
    buf[1] = (uint8_t)(code & 0xFF);
    n = 2;
    if (reason != NULL && reason_len > 0) {
      size_t copy = reason_len > 123 ? 123 : reason_len;
      memcpy(buf + 2, reason, copy);
      n += copy;
    }
  }
  (void)ws_send_frame(ws, WS_OP_CLOSE, buf, n, close_after);
}

static void ws_fail_protocol(ws_conn_t *ws, uint16_t code) {
  if (ws->close_code == 0)
    ws->close_code = code;
  ws_send_close_internal(ws, code, NULL, 0, 1);
}

/* ================= Парсинг заголовков HTTP Upgrade ================= */

static int ws_find_header(const char *headers, size_t headers_len,
                          const char *name, const char **out_val,
                          size_t *out_len) {
  size_t nlen = strlen(name);
  size_t i = 0;
  while (i < headers_len) {
    size_t line_start = i;
    while (i < headers_len && headers[i] != '\r' && headers[i] != '\n')
      i++;
    size_t line_end = i;
    if (i < headers_len && headers[i] == '\r')
      i++;
    if (i < headers_len && headers[i] == '\n')
      i++;

    const char *colon =
        (const char *)memchr(headers + line_start, ':', line_end - line_start);
    if (colon == NULL)
      continue;

    size_t klen = (size_t)(colon - (headers + line_start));
    const char *k = headers + line_start;
    while (klen > 0 && (*k == ' ' || *k == '\t')) {
      k++;
      klen--;
    }
    while (klen > 0 && (k[klen - 1] == ' ' || k[klen - 1] == '\t'))
      klen--;

    if (klen == nlen && strncasecmp(k, name, nlen) == 0) {
      const char *v = colon + 1;
      size_t vlen = (size_t)((headers + line_end) - v);
      while (vlen > 0 && (*v == ' ' || *v == '\t')) {
        v++;
        vlen--;
      }
      while (vlen > 0 && (v[vlen - 1] == ' ' || v[vlen - 1] == '\t'))
        vlen--;
      *out_val = v;
      *out_len = vlen;
      return 1;
    }
  }
  return 0;
}

static int ws_header_has_token(const char *headers, size_t headers_len,
                               const char *name, const char *token) {
  size_t nlen = strlen(name);
  size_t tlen = strlen(token);
  size_t i = 0;

  while (i < headers_len) {
    size_t line_start = i;
    while (i < headers_len && headers[i] != '\r' && headers[i] != '\n')
      i++;
    size_t line_end = i;
    if (i < headers_len && headers[i] == '\r')
      i++;
    if (i < headers_len && headers[i] == '\n')
      i++;

    const char *colon =
        (const char *)memchr(headers + line_start, ':', line_end - line_start);
    if (colon == NULL)
      continue;

    size_t klen = (size_t)(colon - (headers + line_start));
    const char *k = headers + line_start;
    while (klen > 0 && (*k == ' ' || *k == '\t')) {
      k++;
      klen--;
    }
    while (klen > 0 && (k[klen - 1] == ' ' || k[klen - 1] == '\t'))
      klen--;

    if (klen != nlen || strncasecmp(k, name, nlen) != 0)
      continue;

    const char *p = colon + 1;
    const char *end = headers + line_end;
    while (p < end) {
      const char *comma = (const char *)memchr(p, ',', (size_t)(end - p));
      const char *seg_end = comma ? comma : end;
      const char *s = p;
      size_t slen = (size_t)(seg_end - s);
      while (slen > 0 && (*s == ' ' || *s == '\t')) {
        s++;
        slen--;
      }
      while (slen > 0 && (s[slen - 1] == ' ' || s[slen - 1] == '\t'))
        slen--;
      if (slen == tlen && strncasecmp(s, token, tlen) == 0)
        return 1;
      p = comma ? (comma + 1) : end;
    }
  }
  return 0;
}

/* ================= HTTP 101 Switching Protocols ================= */

static const char ws_http_400[] =
    "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: "
    "close\r\n\r\n";
static const char ws_http_404[] =
    "HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\nContent-Type: "
    "text/plain\r\nConnection: close\r\n\r\nNot Found";
static const char ws_http_426[] =
    "HTTP/1.1 426 Upgrade Required\r\nSec-WebSocket-Version: 13\r\n"
    "Content-Length: 0\r\nConnection: close\r\n\r\n";
static const char ws_http_500[] =
    "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\nConnection: "
    "close\r\n\r\n";

int ws_try_upgrade(uv_tcp_t *client, uv_close_cb on_uv_close, void *router,
                   uint8_t method_id, const char *url, size_t url_len,
                   const char *headers, size_t headers_len,
                   ws_conn_t **out_ws) {
  *out_ws = NULL;

  if (!ws_header_has_token(headers, headers_len, "Upgrade", "websocket")) {
    return 0;
  }

  /* RFC 6455: метод обязан быть GET (method_id == 1) */
  if (method_id != 1 ||
      !ws_header_has_token(headers, headers_len, "Connection", "upgrade")) {
    ws_send_http_and_close(client, on_uv_close, ws_http_400,
                           sizeof(ws_http_400) - 1);
    return -1;
  }

  const char *ver = NULL;
  size_t ver_len = 0;
  if (!ws_find_header(headers, headers_len, "Sec-WebSocket-Version", &ver,
                      &ver_len) ||
      ver_len != 2 || memcmp(ver, "13", 2) != 0) {
    ws_send_http_and_close(client, on_uv_close, ws_http_426,
                           sizeof(ws_http_426) - 1);
    return -1;
  }

  const char *key = NULL;
  size_t key_len = 0;
  if (!ws_find_header(headers, headers_len, "Sec-WebSocket-Key", &key,
                      &key_len) ||
      key_len != 24) {
    ws_send_http_and_close(client, on_uv_close, ws_http_400,
                           sizeof(ws_http_400) - 1);
    return -1;
  }

  int32_t route_id = -1;
  char *custom_resp = NULL;
  size_t custom_len = 0;
  int custom_owned = 1;

  int accepted =
      mojo_ws_upgrade(router, url, url_len, headers, headers_len, &route_id,
                      &custom_resp, &custom_len, &custom_owned);
  if (!accepted || route_id < 0) {
    if (custom_resp != NULL && custom_len > 0) {
      ws_send_http_and_close(client, on_uv_close, custom_resp, custom_len);
      if (custom_owned == 0)
        free(custom_resp);
    } else {
      if (custom_resp != NULL && custom_owned == 0)
        free(custom_resp);
      ws_send_http_and_close(client, on_uv_close, ws_http_404,
                             sizeof(ws_http_404) - 1);
    }
    return -1;
  }

  /* Считаем Sec-WebSocket-Accept = Base64(SHA1(key + GUID)) */
  static const char guid[] = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
  uint8_t sha_in[60];
  memcpy(sha_in, key, 24);
  memcpy(sha_in + 24, guid, 36);

  uint8_t digest[20];
  sha1_compute(sha_in, 60, digest);

  char accept_b64[29];
  base64_encode_20(digest, accept_b64);

  ws_conn_t *ws = (ws_conn_t *)calloc(1, sizeof(ws_conn_t));
  if (WS_UNLIKELY(ws == NULL)) {
    ws_send_http_and_close(client, on_uv_close, ws_http_500,
                           sizeof(ws_http_500) - 1);
    return -1;
  }

  ws->client = client;
  ws->on_uv_close = on_uv_close;
  ws->router = router;
  ws->route_id = route_id;
  ws->id = ((uint64_t)(tl_ws_worker_id & 0xFF) << 56) |
           (tl_ws_next_seq++ & 0x00FFFFFFFFFFFFFFULL);
  ws->last_active_ms = uv_now(client->loop);

  char resp101[256];
  int rlen = snprintf(resp101, sizeof(resp101),
                      "HTTP/1.1 101 Switching Protocols\r\n"
                      "Upgrade: websocket\r\n"
                      "Connection: Upgrade\r\n"
                      "Sec-WebSocket-Accept: %s\r\n"
                      "\r\n",
                      accept_b64);
  if (WS_UNLIKELY(rlen <= 0 || (size_t)rlen >= sizeof(resp101))) {
    free(ws);
    ws_send_http_and_close(client, on_uv_close, ws_http_500,
                           sizeof(ws_http_500) - 1);
    return -1;
  }

  if (ws_send_raw_iov(ws, (const uint8_t *)resp101, (size_t)rlen, NULL, 0, 0,
                      1) != 0) {
    free(ws);
    return -1;
  }

  ws_list_link(ws);
  ws->opened = 1;
  *out_ws = ws;

  mojo_ws_open(router, route_id, ws, url, url_len, headers, headers_len);
  return 1;
}

/* ================= Парсер фреймов RFC 6455 ================= */

static inline int ws_is_valid_close_code(uint16_t code) {
  return (code >= 1000 && code <= 1003) || (code >= 1007 && code <= 1011) ||
         (code >= 3000 && code <= 4999);
}

static int ws_msg_reserve(ws_conn_t *ws, size_t need) {
  if (WS_LIKELY(ws->msg_cap >= need))
    return 0;
  size_t new_cap = ws->msg_cap ? ws->msg_cap : 1024;
  while (new_cap < need) {
    if (new_cap > g_ws_max_message_size / 2) {
      new_cap = g_ws_max_message_size;
      break;
    }
    new_cap *= 2;
  }
  if (new_cap < need)
    new_cap = need;
  uint8_t *nb = (uint8_t *)realloc(ws->msg_buf, new_cap);
  if (WS_UNLIKELY(nb == NULL))
    return -1;
  ws->msg_buf = nb;
  ws->msg_cap = new_cap;
  return 0;
}

static void ws_handle_control_frame(ws_conn_t *ws) {
  size_t len = (size_t)ws->frame_len;
  switch (ws->frame_opcode) {
  case WS_OP_PING:
    if (!ws->close_sent) {
      (void)ws_send_frame(ws, WS_OP_PONG, ws->ctrl_buf, len, 0);
    }
    break;

  case WS_OP_PONG:
    ws->awaiting_pong = 0;
    break;

  case WS_OP_CLOSE: {
    if (len == 1) {
      ws_fail_protocol(ws, 1002);
      return;
    }
    uint16_t code = 1005;
    if (len >= 2) {
      code = (uint16_t)(((uint16_t)ws->ctrl_buf[0] << 8) | ws->ctrl_buf[1]);
      if (!ws_is_valid_close_code(code)) {
        ws_fail_protocol(ws, 1002);
        return;
      }
      if (len > 2) {
        uint8_t st = utf8_validate_step(UTF8_ACCEPT, ws->ctrl_buf + 2, len - 2);
        if (st != UTF8_ACCEPT) {
          ws_fail_protocol(ws, 1007);
          return;
        }
      }
    }
    ws->close_code = code;
    if (!ws->close_sent) {
      ws_send_close_internal(ws, (code == 1005) ? 0 : code, NULL, 0, 1);
    } else {
      ws->closing = 1;
      if (ws->client != NULL && !uv_is_closing((uv_handle_t *)ws->client)) {
        uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
      }
    }
    break;
  }

  default:
    ws_fail_protocol(ws, 1002);
    break;
  }
}

void ws_on_read(ws_conn_t *ws, uint8_t *data, size_t len) {
  if (WS_UNLIKELY(ws == NULL || ws->closing || ws->closed ||
                  uv_is_closing((uv_handle_t *)ws->client))) {
    return;
  }

  ws->last_active_ms = uv_now(ws->client->loop);
  size_t pos = 0;

  while (pos < len ||
         (ws->parse_state == WS_PARSE_PAYLOAD && ws->frame_len == 0)) {
    if (WS_UNLIKELY(ws->closing || ws->closed ||
                    uv_is_closing((uv_handle_t *)ws->client))) {
      break;
    }

    switch (ws->parse_state) {
    case WS_PARSE_HDR0: {
      uint8_t b0 = data[pos++];
      if (WS_UNLIKELY((b0 & 0x70U) != 0)) {
        ws_fail_protocol(ws, 1002);
        return;
      }
      uint8_t fin = (b0 & 0x80U) ? 1 : 0;
      uint8_t op = (uint8_t)(b0 & 0x0FU);
      int is_ctrl = (op & 0x08U) != 0;

      if (is_ctrl) {
        if (WS_UNLIKELY(!fin || (op != WS_OP_CLOSE && op != WS_OP_PING &&
                                 op != WS_OP_PONG))) {
          ws_fail_protocol(ws, 1002);
          return;
        }
      } else {
        if (op == WS_OP_CONT) {
          if (WS_UNLIKELY(ws->frag_opcode == 0)) {
            ws_fail_protocol(ws, 1002);
            return;
          }
        } else if (op == WS_OP_TEXT || op == WS_OP_BINARY) {
          if (WS_UNLIKELY(ws->frag_opcode != 0)) {
            ws_fail_protocol(ws, 1002);
            return;
          }
        } else {
          ws_fail_protocol(ws, 1002);
          return;
        }
      }

      ws->frame_fin = fin;
      ws->frame_opcode = op;
      ws->parse_state = WS_PARSE_HDR1;
      break;
    }

    case WS_PARSE_HDR1: {
      uint8_t b1 = data[pos++];
      if (WS_UNLIKELY((b1 & 0x80U) == 0)) {
        /* Клиентские фреймы обязаны быть замаскированы по RFC 6455 */
        ws_fail_protocol(ws, 1002);
        return;
      }
      uint8_t len7 = (uint8_t)(b1 & 0x7FU);
      int is_ctrl = (ws->frame_opcode & 0x08U) != 0;
      if (WS_UNLIKELY(is_ctrl && len7 > 125)) {
        ws_fail_protocol(ws, 1002);
        return;
      }

      ws->mask_got = 0;
      ws->mask_off = 0;
      ws->frame_read = 0;

      if (len7 <= 125) {
        ws->frame_len = len7;
        ws->parse_state = WS_PARSE_MASK;
      } else if (len7 == 126) {
        ws->ext_len_need = 2;
        ws->ext_len_got = 0;
        ws->parse_state = WS_PARSE_EXT_LEN;
      } else {
        ws->ext_len_need = 8;
        ws->ext_len_got = 0;
        ws->parse_state = WS_PARSE_EXT_LEN;
      }
      break;
    }

    case WS_PARSE_EXT_LEN: {
      size_t need = (size_t)(ws->ext_len_need - ws->ext_len_got);
      size_t avail = len - pos;
      size_t take = avail < need ? avail : need;
      memcpy(ws->ext_buf + ws->ext_len_got, data + pos, take);
      ws->ext_len_got = (uint8_t)(ws->ext_len_got + take);
      pos += take;

      if (ws->ext_len_got < ws->ext_len_need)
        break;

      uint64_t flen = 0;
      if (ws->ext_len_need == 2) {
        flen = ((uint64_t)ws->ext_buf[0] << 8) | (uint64_t)ws->ext_buf[1];
      } else {
        if (WS_UNLIKELY((ws->ext_buf[0] & 0x80U) != 0)) {
          ws_fail_protocol(ws, 1002);
          return;
        }
        for (int i = 0; i < 8; i++) {
          flen = (flen << 8) | (uint64_t)ws->ext_buf[i];
        }
      }

      if (WS_UNLIKELY(flen > g_ws_max_message_size)) {
        ws_fail_protocol(ws, 1009);
        return;
      }
      ws->frame_len = flen;
      ws->parse_state = WS_PARSE_MASK;
      break;
    }

    case WS_PARSE_MASK: {
      size_t need = (size_t)(4 - ws->mask_got);
      size_t avail = len - pos;
      size_t take = avail < need ? avail : need;
      memcpy(ws->mask_key + ws->mask_got, data + pos, take);
      ws->mask_got = (uint8_t)(ws->mask_got + take);
      pos += take;

      if (ws->mask_got == 4) {
        ws->parse_state = WS_PARSE_PAYLOAD;
      }
      break;
    }

    case WS_PARSE_PAYLOAD: {
      uint64_t rem = ws->frame_len - ws->frame_read;
      size_t avail = len - pos;
      size_t take = ((uint64_t)avail < rem) ? avail : (size_t)rem;
      int is_ctrl = (ws->frame_opcode & 0x08U) != 0;

      if (is_ctrl) {
        if (take > 0) {
          memcpy(ws->ctrl_buf + ws->frame_read, data + pos, take);
          ws_unmask_inplace(ws->ctrl_buf + ws->frame_read, take, ws->mask_key,
                            ws->mask_off);
          ws->mask_off = (uint8_t)((ws->mask_off + take) & 3U);
          ws->frame_read += take;
          pos += take;
        }
        if (ws->frame_read == ws->frame_len) {
          ws->parse_state = WS_PARSE_HDR0;
          ws_handle_control_frame(ws);
        }
        break;
      }

      /* Zero-copy fast-path: целый нефрагментированный фрейм целиком в read_buf
       */
      if (WS_LIKELY(ws->frag_opcode == 0 && ws->frame_fin == 1 &&
                    ws->frame_read == 0 && (uint64_t)avail >= ws->frame_len)) {
        size_t flen = (size_t)ws->frame_len;
        uint8_t *payload = data + pos;
        int is_text = (ws->frame_opcode == WS_OP_TEXT);

        if (flen > 0) {
          ws_unmask_inplace(payload, flen, ws->mask_key, 0);
          if (is_text &&
              utf8_validate_step(UTF8_ACCEPT, payload, flen) != UTF8_ACCEPT) {
            ws_fail_protocol(ws, 1007);
            return;
          }
        }

        pos += flen;
        ws->parse_state = WS_PARSE_HDR0;
        mojo_ws_message(ws->router, ws->route_id, ws, payload, flen, is_text);
        break;
      }

      /* Сборка фрагментированного или разрезанного между TCP-пакетами сообщения
       */
      if (ws->frag_opcode == 0) {
        ws->frag_opcode = ws->frame_opcode;
        ws->utf8_state = UTF8_ACCEPT;
        ws->msg_len = 0;
      }

      if (WS_UNLIKELY(ws->msg_len + take > g_ws_max_message_size)) {
        ws_fail_protocol(ws, 1009);
        return;
      }

      if (take > 0) {
        if (WS_UNLIKELY(ws_msg_reserve(ws, ws->msg_len + take) != 0)) {
          ws_fail_protocol(ws, 1011);
          return;
        }
        uint8_t *dst = ws->msg_buf + ws->msg_len;
        memcpy(dst, data + pos, take);
        ws_unmask_inplace(dst, take, ws->mask_key, ws->mask_off);
        ws->mask_off = (uint8_t)((ws->mask_off + take) & 3U);

        if (ws->frag_opcode == WS_OP_TEXT) {
          ws->utf8_state = utf8_validate_step(ws->utf8_state, dst, take);
          if (WS_UNLIKELY(ws->utf8_state == UTF8_REJECT)) {
            ws_fail_protocol(ws, 1007);
            return;
          }
        }

        ws->msg_len += take;
        ws->frame_read += take;
        pos += take;
      }

      if (ws->frame_read == ws->frame_len) {
        ws->parse_state = WS_PARSE_HDR0;
        if (ws->frame_fin == 1) {
          int is_text = (ws->frag_opcode == WS_OP_TEXT);
          if (WS_UNLIKELY(is_text && ws->utf8_state != UTF8_ACCEPT)) {
            ws_fail_protocol(ws, 1007);
            return;
          }

          uint8_t *msg_ptr = ws->msg_buf;
          size_t msg_len = ws->msg_len;
          ws->frag_opcode = 0;
          ws->utf8_state = UTF8_ACCEPT;
          ws->msg_len = 0;

          mojo_ws_message(ws->router, ws->route_id, ws, msg_ptr, msg_len,
                          is_text);

          /* Возвращаем буфер сборки, чтобы молчащие WS не держали лишнюю RAM */
          if (ws->msg_buf != NULL) {
            free(ws->msg_buf);
            ws->msg_buf = NULL;
            ws->msg_cap = 0;
          }
        }
      }
      break;
    }
    }
  }
}

void ws_on_close(ws_conn_t *ws) {
  if (ws == NULL)
    return;
  ws_list_unlink(ws);
  ws->closed = 1;
  ws->closing = 1;

  if (ws->opened) {
    uint16_t code = ws->close_code ? ws->close_code : 1006;
    mojo_ws_close(ws->router, ws->route_id, ws, code);
  }

  free(ws->msg_buf);
  ws->msg_buf = NULL;
  free(ws);
}

/* ================= Heartbeat (Ping/Pong) и Graceful Shutdown =================
 */

void ws_sweep_timeouts(uint64_t now_ms) {
  if (g_ws_ping_interval_ms <= 0)
    return;

  uint64_t ping_iv = (uint64_t)g_ws_ping_interval_ms;
  uint64_t pong_to = (uint64_t)g_ws_pong_timeout_ms;

  ws_conn_t *ws = tl_ws_head;
  while (ws != NULL) {
    ws_conn_t *next = ws->next;
    if (!ws->closing && !ws->closed && ws->client != NULL &&
        !uv_is_closing((uv_handle_t *)ws->client)) {
      if (ws->awaiting_pong) {
        if (now_ms > ws->ping_sent_ms &&
            (now_ms - ws->ping_sent_ms) >= pong_to) {
          ws->closing = 1;
          uv_close((uv_handle_t *)ws->client, ws->on_uv_close);
        }
      } else if (now_ms > ws->last_active_ms &&
                 (now_ms - ws->last_active_ms) >= ping_iv) {
        ws->awaiting_pong = 1;
        ws->ping_sent_ms = now_ms;
        (void)ws_send_frame(ws, WS_OP_PING, NULL, 0, 0);
      }
    }
    ws = next;
  }
}

void ws_worker_close_all(void) {
  static const char reason[] = "Going Away";
  ws_conn_t *ws = tl_ws_head;
  while (ws != NULL) {
    ws_conn_t *next = ws->next;
    if (!ws->closing && !ws->closed) {
      ws_send_close_internal(ws, 1001, reason, sizeof(reason) - 1, 1);
    }
    ws = next;
  }
}

/* ================= Публичный FFI для Mojo ================= */

int ws_send_text(ws_conn_t *ws, const char *data, size_t len) {
  if (WS_UNLIKELY(ws == NULL || ws->closing || ws->closed))
    return -1;
  return ws_send_frame(ws, WS_OP_TEXT, (const uint8_t *)data, len, 0);
}

int ws_send_binary(ws_conn_t *ws, const uint8_t *data, size_t len) {
  if (WS_UNLIKELY(ws == NULL || ws->closing || ws->closed))
    return -1;
  return ws_send_frame(ws, WS_OP_BINARY, data, len, 0);
}

void ws_close_conn(ws_conn_t *ws, uint16_t code, const char *reason,
                   size_t reason_len) {
  if (ws == NULL || ws->closed)
    return;
  if (ws->close_code == 0)
    ws->close_code = code ? code : 1000;
  ws_send_close_internal(ws, code ? code : 1000, reason, reason_len, 1);
}

uint64_t ws_get_id(const ws_conn_t *ws) { return ws ? ws->id : 0; }

void ws_set_user_id(ws_conn_t *ws, uint64_t user_id) {
  if (ws)
    ws->user_id = user_id;
}

uint64_t ws_get_user_id(const ws_conn_t *ws) { return ws ? ws->user_id : 0; }

void ws_set_tag(ws_conn_t *ws, const char *tag, size_t len) {
  if (ws == NULL)
    return;
  if (tag == NULL || len == 0) {
    ws->tag[0] = '\0';
    ws->tag_len = 0;
    return;
  }
  size_t n = len >= WS_TAG_MAX ? (WS_TAG_MAX - 1) : len;
  memcpy(ws->tag, tag, n);
  ws->tag[n] = '\0';
  ws->tag_len = n;
}

const char *ws_get_tag(const ws_conn_t *ws, size_t *out_len) {
  if (ws == NULL) {
    if (out_len)
      *out_len = 0;
    return "";
  }
  if (out_len)
    *out_len = ws->tag_len;
  return ws->tag;
}
