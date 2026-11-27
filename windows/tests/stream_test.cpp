// Offline integration test. Both listeners bind ephemeral loopback ports and
// the callback only records pad numbers in memory. No USB or service account.
#include "../stream.cpp"
#include <cassert>
#include <iostream>

int main() {
    Listener web, preview;
    std::atomic_bool connected{false};
    std::atomic<int> selected{2}, count{0}, last{0};
    auto fire = [&](int pad) {
        if (!connected) return false;
        ++count;
        last = pad;
        return true;
    };
    int port = web.start(0, 4, [&](httplib::Server &server) {
        configureWebhook(server, "offline", fire);
    });
    assert(port > 0);
    httplib::Client http("127.0.0.1", port);
    http.set_read_timeout(3);
    const std::string prefix = "/light/offline/";
    auto status = [](const httplib::Result &res) {
        assert(res);
        return res->status;
    };
    assert(status(http.Get(prefix + "1")) == 503);
    assert(status(http.Post("/light/other/1", "", "text/plain")) == 404);
    assert(status(http.Head(prefix + "1")) == 405);
    auto options = http.Options(prefix + "2");
    assert(status(options) == 204 && options->get_header_value("Access-Control-Allow-Origin") == "*");
    assert(count == 0);
    connected = true;
    for (int pad = 1; pad <= 9; ++pad) {
        const std::string path = prefix + std::to_string(pad);
        assert(status(http.Get(path)) == 204 && last == pad);
        assert(status(http.Post(path, "{}", "application/json")) == 204 && last == pad);
    }
    assert(count == 18);
    const int wsPort = preview.start(0, 4, [&](httplib::Server &server) {
        configurePreview(server, [&] { return fire(selected.load()); });
    });
    assert(wsPort > 0 && port != wsPort);
    const std::string url = "ws://127.0.0.1:" + std::to_string(wsPort) + "/";
    httplib::ws::WebSocketClient denied(url, {{"Origin", "https://example.invalid"}});
    assert(!denied.connect());
    httplib::ws::WebSocketClient absent(url);
    assert(!absent.connect());
    httplib::ws::WebSocketClient socket(url, {{"Origin", "https://tikfinity.com"}});
    socket.set_read_timeout(3);
    assert(socket.connect());
    auto send = [&](Json message) {
        assert(socket.send(message.dump()));
        std::string reply;
        assert(socket.read(reply) == httplib::ws::Text);
        return Json::parse(reply);
    };
    for (const char *method : {"GetInfo", "GetActions", "GetEvents"}) {
        const auto reply = send({{"id", "42"}, {"request", method}});
        assert(reply["id"] == "42" && reply["status"] == "ok");
    }
    const Json args = {{"username", "offline"}, {"tikfinityUsername", "offline"}};
    Json manual = {{"request", "DoAction"}, {"action", {{"id", actionId}, {"name", actionName}}},
                   {"args", args}, {"id", "manual"}};
    Json event = manual;
    event["args"]["coins"] = 1;
    assert(send(event)["status"] == "error" && count == 18);
    assert(send(manual)["status"] == "ok" && last == 2);
    assert(send(manual)["status"] == "ok" && count == 20);
    selected = 9;
    assert(send(manual)["status"] == "ok" && last == 9);
    connected = false;
    assert(send(manual)["status"] == "error" && count == 21);
    const auto start = std::chrono::steady_clock::now();
    preview.stop();
    assert(std::chrono::steady_clock::now() - start < std::chrono::seconds(4));
    std::string end;
    assert(socket.read(end) == httplib::ws::Fail);
    assert(status(http.Get(prefix + "2")) == 503);
    web.stop();
    std::cout << "PASS nine HTTP links, preview origin and manual action filter, repeated clicks, independent stop\n";
}
