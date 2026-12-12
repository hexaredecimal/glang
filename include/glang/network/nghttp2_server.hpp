#ifndef GLANG_NETWORK_NGHTTP2_SERVER_HPP
#define GLANG_NETWORK_NGHTTP2_SERVER_HPP

#include <nghttp2/nghttp2.h>
#include <winsock2.h>
#include <ws2tcpip.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <memory>
#include <string>
#include <unordered_map>

namespace glang_network {

struct Response {
  int status = 200;
  std::string content_type = "text/plain; charset=utf-8";
  std::string body;
};

using Dispatch =
    int (*)(void*, const char*, const char*, const char*, void*);

struct Stream {
  std::string method;
  std::string path;
  std::string body;
  Response response;
  std::size_t response_offset = 0;
  bool request_rejected = false;
};

struct Connection {
  void* router = nullptr;
  Dispatch dispatch = nullptr;
  std::unordered_map<int32_t, std::unique_ptr<Stream>> streams;
};

inline thread_local std::string last_error;

inline nghttp2_ssize send_callback(nghttp2_session*, const uint8_t*,
                                   std::size_t length, int, void*) {
  return static_cast<nghttp2_ssize>(length);
}

inline int begin_headers_callback(nghttp2_session*, const nghttp2_frame* frame,
                                  void* user_data) {
  if (frame->hd.type != NGHTTP2_HEADERS ||
      frame->headers.cat != NGHTTP2_HCAT_REQUEST) {
    return 0;
  }
  auto* connection = static_cast<Connection*>(user_data);
  connection->streams[frame->hd.stream_id] = std::make_unique<Stream>();
  return 0;
}

inline int header_callback(nghttp2_session*, const nghttp2_frame* frame,
                           const uint8_t* name, std::size_t name_length,
                           const uint8_t* value, std::size_t value_length,
                           uint8_t, void* user_data) {
  if (frame->hd.type != NGHTTP2_HEADERS) {
    return 0;
  }
  auto* connection = static_cast<Connection*>(user_data);
  auto found = connection->streams.find(frame->hd.stream_id);
  if (found == connection->streams.end()) {
    return 0;
  }
  auto& stream = *found->second;
  const std::string header_name(reinterpret_cast<const char*>(name),
                                name_length);
  const std::string header_value(reinterpret_cast<const char*>(value),
                                 value_length);
  if (header_name == ":method") {
    stream.method = header_value;
  } else if (header_name == ":path") {
    stream.path = header_value;
  }
  return 0;
}

inline int data_chunk_callback(nghttp2_session* session, uint8_t,
                               int32_t stream_id,
                               const uint8_t* data, std::size_t length,
                               void* user_data) {
  auto* connection = static_cast<Connection*>(user_data);
  auto found = connection->streams.find(stream_id);
  if (found == connection->streams.end()) {
    return 0;
  }
  constexpr std::size_t max_body_size = 1024 * 1024;
  Stream& stream = *found->second;
  if (stream.request_rejected) {
    return 0;
  }
  auto& body = stream.body;
  if (length > max_body_size - body.size()) {
    stream.request_rejected = true;
    nghttp2_submit_rst_stream(session, NGHTTP2_FLAG_NONE, stream_id,
                              NGHTTP2_CANCEL);
    return 0;
  }
  body.append(reinterpret_cast<const char*>(data), length);
  return 0;
}

inline nghttp2_ssize response_data_callback(
    nghttp2_session*, int32_t, uint8_t* buffer, std::size_t length,
    uint32_t* data_flags, nghttp2_data_source* source, void*) {
  auto* stream = static_cast<Stream*>(source->ptr);
  const std::size_t remaining =
      stream->response.body.size() - stream->response_offset;
  const std::size_t count = std::min(length, remaining);
  if (count != 0) {
    std::memcpy(buffer, stream->response.body.data() + stream->response_offset,
                count);
    stream->response_offset += count;
  }
  if (stream->response_offset == stream->response.body.size()) {
    *data_flags |= NGHTTP2_DATA_FLAG_EOF;
  }
  return static_cast<nghttp2_ssize>(count);
}

inline int submit_response(nghttp2_session* session, int32_t stream_id,
                           Stream& stream) {
  const std::string status = std::to_string(stream.response.status);
  nghttp2_nv headers[] = {
      {reinterpret_cast<uint8_t*>(const_cast<char*>(":status")),
       reinterpret_cast<uint8_t*>(const_cast<char*>(status.data())),
       7, status.size(), NGHTTP2_NV_FLAG_NONE},
      {reinterpret_cast<uint8_t*>(const_cast<char*>("content-type")),
       reinterpret_cast<uint8_t*>(const_cast<char*>(
           stream.response.content_type.data())),
       12, stream.response.content_type.size(), NGHTTP2_NV_FLAG_NONE},
  };
  if (stream.response.body.empty()) {
    return nghttp2_submit_response2(session, stream_id, headers, 2, nullptr);
  }
  nghttp2_data_provider2 provider{};
  provider.source.ptr = &stream;
  provider.read_callback = response_data_callback;
  return nghttp2_submit_response2(session, stream_id, headers, 2, &provider);
}

inline int dispatch_stream(nghttp2_session* session, Connection& connection,
                           int32_t stream_id) {
  auto found = connection.streams.find(stream_id);
  if (found == connection.streams.end()) {
    return 0;
  }
  Stream& stream = *found->second;
  if (stream.request_rejected) {
    return 0;
  }
  if (stream.method.empty() || stream.path.empty()) {
    stream.response.status = 400;
    stream.response.body = "Invalid HTTP/2 request";
  } else {
    Response response;
    int result = -1;
    try {
      result = connection.dispatch(connection.router, stream.method.c_str(),
                                   stream.path.c_str(), stream.body.c_str(),
                                   &response);
    } catch (...) {
      result = -1;
    }
    if (result != 0) {
      response.status = 500;
      response.body = "Handler failed";
    }
    stream.response = std::move(response);
  }
  return submit_response(session, stream_id, stream);
}

inline int frame_recv_callback(nghttp2_session* session,
                               const nghttp2_frame* frame, void* user_data) {
  auto* connection = static_cast<Connection*>(user_data);
  if ((frame->hd.type == NGHTTP2_HEADERS &&
       (frame->hd.flags & NGHTTP2_FLAG_END_STREAM) != 0) ||
      (frame->hd.type == NGHTTP2_DATA &&
       (frame->hd.flags & NGHTTP2_FLAG_END_STREAM) != 0)) {
    return dispatch_stream(session, *connection, frame->hd.stream_id);
  }
  return 0;
}

inline int stream_close_callback(nghttp2_session*, int32_t stream_id,
                                 uint32_t, void* user_data) {
  auto* connection = static_cast<Connection*>(user_data);
  connection->streams.erase(stream_id);
  return 0;
}

inline bool send_pending(nghttp2_session* session, SOCKET socket) {
  const uint8_t* data = nullptr;
  for (;;) {
    const nghttp2_ssize length = nghttp2_session_mem_send(session, &data);
    if (length < 0) {
      last_error = nghttp2_strerror(static_cast<int>(length));
      return false;
    }
    if (length == 0) {
      return true;
    }
    std::size_t offset = 0;
    while (offset < static_cast<std::size_t>(length)) {
      const int chunk = static_cast<int>(std::min<std::size_t>(
          static_cast<std::size_t>(length) - offset, 64 * 1024));
      const int sent = ::send(socket,
                              reinterpret_cast<const char*>(data + offset),
                              chunk, 0);
      if (sent <= 0) {
        return false;
      }
      offset += static_cast<std::size_t>(sent);
    }
  }
}

inline void serve_connection(SOCKET socket, void* router, Dispatch dispatch) {
  Connection connection;
  connection.router = router;
  connection.dispatch = dispatch;
  nghttp2_session_callbacks* callbacks = nullptr;
  nghttp2_session* session = nullptr;
  if (nghttp2_session_callbacks_new(&callbacks) != 0) {
    last_error = "nghttp2 callback allocation failed";
    return;
  }
  nghttp2_session_callbacks_set_send_callback2(callbacks, send_callback);
  nghttp2_session_callbacks_set_on_begin_headers_callback(
      callbacks, begin_headers_callback);
  nghttp2_session_callbacks_set_on_header_callback(callbacks, header_callback);
  nghttp2_session_callbacks_set_on_data_chunk_recv_callback(
      callbacks, data_chunk_callback);
  nghttp2_session_callbacks_set_on_frame_recv_callback(callbacks,
                                                        frame_recv_callback);
  nghttp2_session_callbacks_set_on_stream_close_callback(
      callbacks, stream_close_callback);
  const int created =
      nghttp2_session_server_new(&session, callbacks, &connection);
  nghttp2_session_callbacks_del(callbacks);
  if (created != 0) {
    last_error = nghttp2_strerror(created);
    return;
  }

  uint8_t buffer[16 * 1024];
  for (;;) {
    const int received =
        ::recv(socket, reinterpret_cast<char*>(buffer), sizeof(buffer), 0);
    if (received <= 0) {
      break;
    }
    const nghttp2_ssize consumed =
        nghttp2_session_mem_recv(session, buffer, received);
    if (consumed < 0 || !send_pending(session, socket)) {
      if (consumed < 0) {
        last_error = nghttp2_strerror(static_cast<int>(consumed));
      }
      break;
    }
  }
  nghttp2_session_del(session);
}

}  // namespace glang_network

extern "C" void glang_network_set_status(void* output, int status) {
  static_cast<glang_network::Response*>(output)->status = status;
}

extern "C" void glang_network_set_content_type(void* output,
                                                const char* value) {
  static_cast<glang_network::Response*>(output)->content_type =
      value == nullptr ? "application/octet-stream" : value;
}

extern "C" void glang_network_set_body(void* output, const char* value,
                                       std::size_t length) {
  auto* response = static_cast<glang_network::Response*>(output);
  response->body.assign(value == nullptr ? "" : value,
                        value == nullptr ? 0 : length);
}

extern "C" const char* glang_network_last_error() {
  return glang_network::last_error.c_str();
}

extern "C" int glang_network_serve(const char* host, uint16_t port,
                                    int backlog, int max_connections,
                                    void* router,
                                    glang_network::Dispatch dispatch) {
  glang_network::last_error.clear();
  if (dispatch == nullptr) {
    glang_network::last_error = "HTTP/2 handler dispatcher is null";
    return -1;
  }
  WSADATA winsock_data{};
  if (WSAStartup(MAKEWORD(2, 2), &winsock_data) != 0) {
    glang_network::last_error = "WSAStartup failed";
    return -1;
  }

  addrinfo hints{};
  hints.ai_family = AF_INET;
  hints.ai_socktype = SOCK_STREAM;
  hints.ai_protocol = IPPROTO_TCP;
  hints.ai_flags = AI_PASSIVE;
  addrinfo* addresses = nullptr;
  const std::string host_value = host == nullptr ? "127.0.0.1" : host;
  const std::string service = std::to_string(port);
  const int lookup =
      getaddrinfo(host_value.c_str(), service.c_str(), &hints, &addresses);
  if (lookup != 0) {
    glang_network::last_error = gai_strerrorA(lookup);
    WSACleanup();
    return -1;
  }

  SOCKET listener = INVALID_SOCKET;
  for (addrinfo* address = addresses; address != nullptr;
       address = address->ai_next) {
    listener = ::socket(address->ai_family, address->ai_socktype,
                        address->ai_protocol);
    if (listener == INVALID_SOCKET) {
      continue;
    }
    BOOL reuse = TRUE;
    setsockopt(listener, SOL_SOCKET, SO_REUSEADDR,
               reinterpret_cast<const char*>(&reuse), sizeof(reuse));
    if (::bind(listener, address->ai_addr,
               static_cast<int>(address->ai_addrlen)) == 0 &&
        ::listen(listener, std::max(backlog, 1)) == 0) {
      break;
    }
    closesocket(listener);
    listener = INVALID_SOCKET;
  }
  freeaddrinfo(addresses);
  if (listener == INVALID_SOCKET) {
    glang_network::last_error = "Unable to bind the HTTP/2 listener";
    WSACleanup();
    return -1;
  }

  int accepted = 0;
  while (max_connections <= 0 || accepted < max_connections) {
    SOCKET client = ::accept(listener, nullptr, nullptr);
    if (client == INVALID_SOCKET) {
      glang_network::last_error = "accept() failed";
      closesocket(listener);
      WSACleanup();
      return -1;
    }
    glang_network::serve_connection(client, router, dispatch);
    shutdown(client, SD_BOTH);
    closesocket(client);
    ++accepted;
  }

  closesocket(listener);
  WSACleanup();
  return accepted;
}

#endif
