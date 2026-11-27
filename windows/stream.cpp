#if defined(_WIN32) && !defined(_WIN32_WINNT)
#define _WIN32_WINNT 0x0A00
#endif
#define CPPHTTPLIB_WEBSOCKET_MAX_PAYLOAD_LENGTH 32768
#define CPPHTTPLIB_HEADER_MAX_COUNT 64
#define CPPHTTPLIB_REQUEST_URI_MAX_LENGTH 2048
#include "vendor/cpp-httplib/httplib.h"
#include "vendor/nlohmann/json.hpp"

#ifdef _WIN32
#include "stream.h"
#include <bcrypt.h>
#endif

#include <array>
#include <atomic>
#include <functional>
#include <memory>
#include <set>
#include <string>
#include <thread>

namespace {
using Json = nlohmann::json;
using Response = httplib::Server::HandlerResponse;
using Hook = std::function<bool(int)>;
constexpr char actionId[] = "0ed98eac-8b32-4b85-bbb2-9d4ce2e3ce82";
constexpr char actionName[] = "IPS · Geschenk übertragen";
constexpr int webhookPort = 35192;
constexpr int previewPort = 8180;

bool matchesPreview(const Json &message) {
    const auto action = message.find("action");
    const auto args = message.find("args");
    if (action == message.end() || !action->is_object() ||
        args == message.end() || !args->is_object()) return false;

    const auto id = action->find("id");
    const auto name = action->find("name");
    if ((id == action->end() && name == action->end()) ||
        (id != action->end() && *id != actionId) ||
        (name != action->end() && *name != actionName)) return false;

    static const std::set<std::string> accountFields = {
        "username", "nickname", "userId", "profilePicturUrl", "profilePictureUrl",
        "tikfinityUserId", "tikfinityUsername"
    };
    if (!args->contains("username") || !args->at("username").is_string() ||
        !args->contains("tikfinityUsername") || !args->at("tikfinityUsername").is_string())
        return false;
    for (auto it = args->begin(); it != args->end(); ++it)
        if (!accountFields.count(it.key())) return false;
    return true;
}

std::string previewReply(const std::string &input, const std::function<bool()> &fire) {
    Json message;
    try {
        // Keep malformed and ambiguous objects out of action selection.
        std::vector<std::set<std::string>> keys;
        message = Json::parse(input, [&](int depth, Json::parse_event_t event, Json &value) {
            if (depth > 32) throw std::invalid_argument("depth");
            if (event == Json::parse_event_t::object_start) keys.emplace_back();
            if (event == Json::parse_event_t::key &&
                !keys.back().insert(value.get_ref<const std::string &>()).second)
                throw std::invalid_argument("duplicate");
            if (event == Json::parse_event_t::object_end) keys.pop_back();
            return true;
        });
    } catch (const std::exception &) {
        return R"({"status":"error","error":"INVALID_REQUEST"})";
    }
    if (!message.is_object() || !message.contains("id") || !message["id"].is_string())
        return R"({"status":"error","error":"INVALID_REQUEST"})";

    Json reply = {{"id", message["id"]}, {"status", "ok"}};
    const auto &request = message["request"];
    const Json events = {{"General", Json::array({"Custom"})}};
    if (request == "GetInfo") {
        reply["info"] = {{"name", "IPS Lichtpult"}, {"os", "Windows"}, {"version", "1.2"}};
    } else if (request == "GetActions") {
        reply["actions"] = Json::array({{
            {"id", actionId}, {"name", actionName}, {"enabled", true}, {"group", "IPS"},
            {"subaction_count", 1}, {"trigger_count", 1}
        }});
        reply["count"] = 1;
    } else if (request == "GetEvents" || (request == "Subscribe" && message["events"] == events)) {
        reply["events"] = events;
    } else if (!(request == "DoAction" && matchesPreview(message) && fire())) {
        reply["status"] = "error";
        reply["error"] = "NOT_ACCEPTED";
    }
    return reply.dump();
}

// Only the UI thread starts/stops a listener. Its worker pool is joined before
// the panel or its callbacks are destroyed. A hidden panel keeps both services.
class Listener {
    std::unique_ptr<httplib::Server> server;
    std::thread worker;
public:
    std::atomic_bool active{false};

    template<class Configure>
    int start(int port, int workers, Configure configure) {
        stop();
        server = std::make_unique<httplib::Server>();
        server->set_address_family(AF_INET);
#ifdef _WIN32
        server->set_socket_options([](socket_t socket) {
            httplib::set_socket_opt(socket, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, 1);
        });
#endif
        server->new_task_queue = [workers] { return new httplib::ThreadPool(2, workers, workers); };
        server->set_read_timeout(3);
        server->set_write_timeout(1);
        server->set_keep_alive_max_count(1);
        server->set_keep_alive_timeout(3);
        server->set_payload_max_length(131072);
        configure(*server);
        const int bound = port == 0 ? server->bind_to_any_port("127.0.0.1")
            : (server->bind_to_port("127.0.0.1", port) ? port : -1);
        if (bound < 1) {
            server.reset();
            return false;
        }
        active = true;
        try {
            worker = std::thread([this] {
                server->listen_after_bind();
                active = false;
            });
        } catch (const std::system_error &) {
            stop();
            return false;
        }
        return bound;
    }
    void stop() {
        active = false;
        if (server) server->stop();
        if (worker.joinable()) worker.join();
        server.reset();
    }
    ~Listener() { stop(); }
};

void configureWebhook(httplib::Server &server, const std::string &token, Hook fire) {
    const std::string prefix = "/light/" + token + "/";
    server.set_default_headers({
        {"Cache-Control", "no-store"}, {"Access-Control-Allow-Origin", "*"},
        {"Access-Control-Allow-Methods", "GET, POST, OPTIONS"},
        {"Access-Control-Allow-Headers", "Content-Type"},
        {"Access-Control-Allow-Private-Network", "true"}
    });
    server.set_pre_routing_handler([prefix](const httplib::Request &req, httplib::Response &res) {
        if (req.has_header("Transfer-Encoding")) res.status = 400;
        else if (req.path.compare(0, prefix.size(), prefix) != 0 ||
                 req.path.size() != prefix.size() + 1 ||
                 req.path.back() < '1' || req.path.back() > '9') res.status = 404;
        else if (req.method != "GET" && req.method != "POST" && req.method != "OPTIONS")
            res.status = 405;
        else return Response::Unhandled;
        return Response::Handled;
    });
    // The regular route handler runs after the declared body is complete.
    auto handle = [fire](const httplib::Request &req, httplib::Response &res) {
        if (req.method == "OPTIONS") res.status = 204;
        else res.status = fire(req.path.back() - '0') ? 204 : 503;
    };
    server.Get("/.*", handle);
    server.Post("/.*", handle);
    server.Options("/.*", handle);
}

void configurePreview(httplib::Server &server, std::function<bool()> fire) {
    server.set_websocket_ping_interval(20);
    server.set_websocket_max_missed_pongs(3);
    server.set_pre_routing_handler([](const httplib::Request &req, httplib::Response &res) {
        const auto origin = req.get_header_value("Origin");
        if (req.get_header_value_count("Origin") == 1 &&
            (origin == "https://tikfinity.com" || origin == "https://app.tikfinity.com" ||
             origin == "https://tikfinity.zerody.one")) return Response::Unhandled;
        res.status = 403;
        return Response::Handled;
    });
    server.WebSocket("/.*", [fire](const httplib::Request &, httplib::ws::WebSocket &socket) {
        std::string message;
        for (;;) {
            const auto result = socket.read(message);
            if (result == httplib::ws::Fail) break;
            if (result == httplib::ws::Text && !socket.send(previewReply(message, fire))) break;
        }
    });
}

#ifdef _WIN32
constexpr std::array<const wchar_t *, 9> titles = {
    L"Blaulicht", L"Geschenk 1 Coin", L"Geschenk 2–99 Coins", L"Geschenk 100+ Coins",
    L"Special", L"Ankündigung", L"Finale", L"Strobo · 1 Sekunde", L"ALLES AUS"
};
constexpr int previewToggle = 101, fieldPicker = 102, previewStatus = 103;
constexpr int webhookToggle = 104, webhookStatus = 105, copyFirst = 200;
constexpr UINT previewResult = WM_APP + 101;
constexpr int dialogWidth = 420, dialogHeight = 490;

std::string persistentToken() {
    // Serialize first launch across multiple copies of the application.
    HANDLE lock = CreateMutexW(nullptr, FALSE, L"Local\\IchPrompteSongs-MiniSpiderFX-StreamToken");
    if (!lock) return {};
    const DWORD acquired = WaitForSingleObject(lock, 1000);
    if (acquired != WAIT_OBJECT_0 && acquired != WAIT_ABANDONED) {
        CloseHandle(lock);
        return {};
    }
    HKEY key = nullptr;
    std::string result;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\IchPrompteSongs\\MiniSpiderFX", 0,
                        nullptr, 0, KEY_QUERY_VALUE | KEY_SET_VALUE, nullptr, &key, nullptr) == ERROR_SUCCESS) {
        std::array<unsigned char, 32> bytes{};
        DWORD size = static_cast<DWORD>(bytes.size());
        LONG status = RegGetValueW(key, nullptr, L"StreamLinkKey", RRF_RT_REG_BINARY, nullptr,
                                   bytes.data(), &size);
        bool valid = status == ERROR_SUCCESS && size == bytes.size();
        if (!valid && (status == ERROR_FILE_NOT_FOUND || status == ERROR_UNSUPPORTED_TYPE ||
                       status == ERROR_MORE_DATA || status == ERROR_SUCCESS)) {
            valid = BCryptGenRandom(nullptr, bytes.data(), static_cast<ULONG>(bytes.size()),
                                    BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0 &&
                    RegSetValueExW(key, L"StreamLinkKey", 0, REG_BINARY, bytes.data(),
                                   static_cast<DWORD>(bytes.size())) == ERROR_SUCCESS;
        }
        if (valid) {
            constexpr char hex[] = "0123456789abcdef";
            for (unsigned char byte : bytes) {
                result.push_back(hex[byte >> 4]);
                result.push_back(hex[byte & 15]);
            }
        }
        RegCloseKey(key);
    }
    ReleaseMutex(lock);
    CloseHandle(lock);
    return result;
}

bool copyText(HWND owner, const std::wstring &text) {
    const size_t byteCount = (text.size() + 1) * sizeof(wchar_t);
    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, byteCount);
    if (!memory) return false;
    void *data = GlobalLock(memory);
    if (!data) { GlobalFree(memory); return false; }
    memcpy(data, text.c_str(), byteCount);
    GlobalUnlock(memory);
    bool copied = false;
    if (OpenClipboard(owner)) {
        copied = EmptyClipboard() && SetClipboardData(CF_UNICODETEXT, memory);
        CloseClipboard();
    }
    if (!copied) GlobalFree(memory);
    return copied;
}

struct Panel {
    HWND window = nullptr;
    HFONT font = nullptr;
    Listener webhook, preview;
    std::atomic<int> pad{2};
    std::atomic<bool (*)(int)> trigger{nullptr};
    unsigned generation = 0;
    std::string token;

    bool fire(int number) const {
        const auto fn = trigger.load();
        return fn && fn(number);
    }
    void toggle(bool isPreview) {
        const int id = isPreview ? previewToggle : webhookToggle;
        Listener &listener = isPreview ? preview : webhook;
        const int status = isPreview ? previewStatus : webhookStatus;
        if (IsDlgButtonChecked(window, id) != BST_CHECKED) {
            if (isPreview) ++generation;
            listener.stop();
            SetDlgItemTextW(window, status, isPreview ? L"Testempfang aus" : L"Empfang AUS");
            return;
        }
        bool started = false;
        if (isPreview) {
            const unsigned current = ++generation;
            started = listener.start(previewPort, 16, [this, current](httplib::Server &server) {
                configurePreview(server, [this, current] {
                    if (!preview.active) return false;
                    const int selected = pad.load();
                    const bool accepted = fire(selected);
                    PostMessageW(window, previewResult, current, accepted ? selected : 0);
                    return accepted;
                });
            });
        } else if (!token.empty()) {
            started = listener.start(webhookPort, 32, [this](httplib::Server &server) {
                configureWebhook(server, token, [this](int n) { return webhook.active && fire(n); });
            });
        }
        if (!started) CheckDlgButton(window, id, BST_UNCHECKED);
        const wchar_t *message = isPreview
            ? (started ? L"Bereit für ▶ Vorschau in TikFinity" : L"Testempfang aus · Port 8180 nicht verfügbar")
            : (started ? L"Empfang AN" : L"Empfang AUS · Lokaler Anschluss nicht verfügbar");
        SetDlgItemTextW(window, status, message);
    }

    void copy(int number) {
        const std::wstring url = L"http://127.0.0.1:35192/light/" +
            std::wstring(token.begin(), token.end()) + L"/" + std::to_wstring(number);
        const std::wstring status = !token.empty() && copyText(window, url)
            ? std::wstring(L"Link kopiert · ") + titles[number - 1]
            : L"Link konnte nicht kopiert werden.";
        SetDlgItemTextW(window, webhookStatus, status.c_str());
    }

    void layout(bool create) {
        const UINT dpi = GetDpiForWindow(window);
        const auto scaled = [dpi](int v) { return MulDiv(v, dpi ? dpi : 96, 96); };
        HFONT previous = font;
        font = CreateFontW(-scaled(14), 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                           DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                           CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Segoe UI");
        auto control = [&](const wchar_t *type, const wchar_t *caption, DWORD style,
                           int id, int x, int y, int width, int height) {
            HWND item = GetDlgItem(window, id);
            if (create) item = CreateWindowExW(0, type, caption, WS_CHILD | WS_VISIBLE | style,
                0, 0, 0, 0, window, reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),
                GetModuleHandleW(nullptr), nullptr);
            MoveWindow(item, scaled(x), scaled(y), scaled(width), scaled(height), TRUE);
            SendMessageW(item, WM_SETFONT, reinterpret_cast<WPARAM>(font), TRUE);
        };
        control(L"BUTTON", L"TikFinity-Testempfang", BS_AUTOCHECKBOX | WS_TABSTOP,
                previewToggle, 20, 12, 370, 26);
        control(L"STATIC", L"Lichtfeld", SS_CENTERIMAGE, 301, 20, 46, 67, 24);
        control(L"COMBOBOX", L"", CBS_DROPDOWNLIST | WS_TABSTOP | WS_VSCROLL,
                fieldPicker, 93, 46, 306, 250);
        control(L"STATIC", L"Testempfang aus", SS_CENTERIMAGE, previewStatus, 20, 77, 384, 24);
        control(L"STATIC", L"", SS_ETCHEDHORZ, 302, 20, 112, 379, 2);
        control(L"BUTTON", L"Stream-Empfang (Webhook-Links)", BS_AUTOCHECKBOX | WS_TABSTOP,
                webhookToggle, 20, 125, 380, 25);
        control(L"STATIC", L"Link in die Webhook-Aktion des Events einfügen.", 0,
                303, 20, 158, 390, 22);
        for (int i = 0; i < 9; ++i) {
            const auto text = std::to_wstring(i + 1) + L"   " + titles[i];
            control(L"STATIC", text.c_str(), SS_CENTERIMAGE, 310 + i, 20, 184 + i * 30, 238, 25);
            control(L"BUTTON", L"Link kopieren", BS_PUSHBUTTON | WS_TABSTOP, copyFirst + i,
                    274, 184 + i * 30, 125, 25);
        }
        control(L"STATIC", L"Empfang AUS", SS_CENTERIMAGE, webhookStatus, 20, 457, 385, 22);
        if (previous) DeleteObject(previous);
        if (create) {
            for (const auto title : titles)
                SendDlgItemMessageW(window, fieldPicker, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(title));
            SendDlgItemMessageW(window, fieldPicker, CB_SETCURSEL, pad.load() - 1, 0);
            if (token.empty()) {
                EnableWindow(GetDlgItem(window, webhookToggle), FALSE);
                for (int i = 0; i < 9; ++i) EnableWindow(GetDlgItem(window, copyFirst + i), FALSE);
                SetDlgItemTextW(window, webhookStatus, L"Linkschlüssel konnte nicht gespeichert werden.");
            }
        }
        RECT size{0, 0, scaled(dialogWidth), scaled(dialogHeight)};
        AdjustWindowRectExForDpi(&size, GetWindowLongW(window, GWL_STYLE), FALSE,
                                GetWindowLongW(window, GWL_EXSTYLE), dpi);
        SetWindowPos(window, nullptr, 0, 0, size.right - size.left, size.bottom - size.top,
                     SWP_NOZORDER | SWP_NOMOVE | SWP_NOACTIVATE);
    }
};
Panel panel;

INT_PTR CALLBACK dialogProc(HWND window, UINT message, WPARAM w, LPARAM l) {
    switch (message) {
    case WM_INITDIALOG:
        panel.window = window;
        SetWindowTextW(window, L"Connect Stream");
        panel.layout(true);
        SetTimer(window, 1, 1000, nullptr);
        return TRUE;
    case WM_TIMER:
        for (const auto id : {previewToggle, webhookToggle}) {
            if (IsDlgButtonChecked(window, id) == BST_CHECKED &&
                !(id == previewToggle ? panel.preview.active : panel.webhook.active)) {
                CheckDlgButton(window, id, BST_UNCHECKED);
                panel.toggle(id == previewToggle);
            }
        }
        return TRUE;
    case WM_DPICHANGED: {
        const auto rect = reinterpret_cast<const RECT *>(l);
        SetWindowPos(window, nullptr, rect->left, rect->top, 0, 0,
                     SWP_NOZORDER | SWP_NOSIZE | SWP_NOACTIVATE);
        panel.layout(false);
        return TRUE;
    }
    case WM_COMMAND: {
        const int id = LOWORD(w);
        if (id == IDCANCEL) { ShowWindow(window, SW_HIDE); return TRUE; }
        if (id == fieldPicker && HIWORD(w) == CBN_SELCHANGE) {
            const auto index = SendDlgItemMessageW(window, fieldPicker, CB_GETCURSEL, 0, 0);
            if (index >= 0 && index < 9) panel.pad = static_cast<int>(index + 1);
            return TRUE;
        }
        if (HIWORD(w) != BN_CLICKED) break;
        if (id == previewToggle || id == webhookToggle) {
            panel.toggle(id == previewToggle);
            return TRUE;
        }
        if (id >= copyFirst && id < copyFirst + 9) {
            panel.copy(id - copyFirst + 1);
            return TRUE;
        }
        break;
    }
    case previewResult:
        if (w == panel.generation && panel.preview.active) {
            const auto text = l >= 1 && l <= 9
                ? std::wstring(L"Letzter Test · ") + titles[static_cast<size_t>(l - 1)]
                : std::wstring(L"USB-Ausgang getrennt");
            SetDlgItemTextW(window, previewStatus, text.c_str());
        }
        return TRUE;
    case WM_CLOSE:
        ShowWindow(window, SW_HIDE);
        return TRUE;
    case WM_DESTROY:
        // Owner destruction also closes an owned modeless dialog.
        panel.preview.stop();
        panel.webhook.stop();
        panel.trigger = nullptr;
        panel.window = nullptr;
        if (panel.font) { DeleteObject(panel.font); panel.font = nullptr; }
        return TRUE;
    }
    return FALSE;
}
#endif
} // namespace

#ifdef _WIN32
void openStreamWindow(HWND owner, bool (*triggerPad)(int)) {
    panel.trigger = triggerPad;
    if (!panel.window) {
        // A modeless Win32 dialog provides standard screen-reader and keyboard
        // roles. Create its controls with the DPI of the owner's monitor.
        struct alignas(DWORD) EmptyDialog {
            DLGTEMPLATE header;
            WORD menu, windowClass, title;
        } dlg{};
        static_assert(offsetof(EmptyDialog, menu) == sizeof(DLGTEMPLATE));
        dlg.header.style = WS_POPUP | WS_CAPTION | WS_SYSMENU | DS_CENTER;
        dlg.header.dwExtendedStyle = WS_EX_TOOLWINDOW;
        dlg.header.cx = 139;
        dlg.header.cy = 110;
        panel.token = persistentToken();
        panel.pad = 2;
        if (!CreateDialogIndirectParamW(GetModuleHandleW(nullptr), &dlg.header, owner, dialogProc, 0)) {
            MessageBoxW(owner, L"Connect Stream konnte nicht geöffnet werden.", L"IPS Lichtpult", MB_ICONERROR);
            return;
        }
        RECT r{}, anchor{};
        GetWindowRect(panel.window, &r);
        GetWindowRect(owner, &anchor);
        MONITORINFO mi{sizeof(MONITORINFO), {}, {}, 0};
        GetMonitorInfoW(MonitorFromWindow(owner, MONITOR_DEFAULTTONEAREST), &mi);
        const int width = r.right - r.left, height = r.bottom - r.top;
        const LONG x = std::max(mi.rcWork.left, std::min(mi.rcWork.right - width,
                              (anchor.left + anchor.right - width) / 2));
        const LONG y = std::max(mi.rcWork.top, std::min(mi.rcWork.bottom - height,
                              (anchor.top + anchor.bottom - height) / 2));
        SetWindowPos(panel.window, nullptr, x, y, 0, 0, SWP_NOZORDER | SWP_NOSIZE | SWP_NOACTIVATE);
    }
    ShowWindow(panel.window, SW_SHOWNORMAL);
    SetForegroundWindow(panel.window);
}

void closeStreamWindow() {
    if (panel.window) DestroyWindow(panel.window);
}
#endif
