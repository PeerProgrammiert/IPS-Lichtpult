#pragma once
#include "desk_core.h"
#include "../USBProfiles.h"
#include <windows.h>
#include <setupapi.h>
#include <cfgmgr32.h>
#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cwctype>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace desk {
using Clock = std::chrono::steady_clock;
inline double seconds() {
    return std::chrono::duration<double>(Clock::now().time_since_epoch()).count();
}

enum class InterfaceModel { Eurolite = USBEurolite51860122, EnttecPro = USBEnttec70304 };

inline bool supportedId(std::wstring id) {
    std::transform(id.begin(), id.end(), id.begin(), [](wchar_t c){ return std::towupper(c); });
    auto first = id.find(L'\\');
    if (first == id.npos || (id.substr(0,first) != L"USB" && id.substr(0,first) != L"FTDIBUS")) return false;
    // Match the hardware part of the instance path, never a device serial.
    id = id.substr(first+1,id.find(L'\\',first+1)-first-1);
    auto token = [&](const wchar_t *value) {
        size_t at = id.find(value);
        if (at == id.npos || (at != 0 && id[at-1] != L'&' && id[at-1] != L'+')) return false;
        wchar_t end = id[at + 8];
        return end == 0 || end == L'&' || end == L'+' || end == L'\\';
    };
    return token(L"VID_0403") && token(L"PID_6001");
}

struct PortCandidate { std::wstring name; bool reportedModel; };

inline USBMatch matchesProduct(DEVINST usbDevice, InterfaceModel model) {
    // DEVPKEY_Device_BusReportedDeviceDesc on the physical USB device, not
    // the FTDI VCP child whose generic driver name can hide the product name.
    static constexpr DEVPROPKEY busDescription{{0x540b947e,0x8b40,0x45bc,
        {0xa8,0xa2,0x6a,0x0b,0x89,0x4c,0xbd,0xa2}},4};
    wchar_t description[256]{};
    ULONG bytes = sizeof description;
    DEVPROPTYPE type{};
    CONFIGRET result = CM_Get_DevNode_PropertyW(usbDevice,&busDescription,&type,
        reinterpret_cast<PBYTE>(description),&bytes,0);
    if (result == CR_NO_SUCH_VALUE) return USBGenericFTDI;
    if (result != CR_SUCCESS || type != DEVPROP_TYPE_STRING || bytes > sizeof description || description[255])
        return USBExcluded;
    char product[1024]{};
    if (!WideCharToMultiByte(CP_UTF8,0,description,-1,product,sizeof product,nullptr,nullptr)) return USBExcluded;
    return usbCandidate(static_cast<USBProfile>(model),0x0403,0x6001,product);
}

inline std::vector<PortCandidate> ports(InterfaceModel model) {
    // GUID_DEVCLASS_PORTS includes the VCP child exposed by the FTDI bus driver.
    const GUID portsClass{0x4d36e978,0xe325,0x11ce,{0xbf,0xc1,0x08,0x00,0x2b,0xe1,0x03,0x18}};
    std::vector<PortCandidate> result;
    HDEVINFO devices = SetupDiGetClassDevsW(&portsClass, nullptr, nullptr, DIGCF_PRESENT);
    if (devices == INVALID_HANDLE_VALUE) return result;
    SP_DEVINFO_DATA dev{};
    dev.cbSize = sizeof dev;
    for (DWORD i=0; SetupDiEnumDeviceInfo(devices,i,&dev); ++i) {
        DEVINST node = dev.DevInst;
        USBMatch match = USBExcluded;
        for (int depth=0; depth<4; ++depth) {
            wchar_t id[MAX_DEVICE_ID_LEN]{};
            if (CM_Get_Device_IDW(node,id,MAX_DEVICE_ID_LEN,0) == CR_SUCCESS && _wcsnicmp(id,L"USB\\",4) == 0) {
                if (supportedId(id)) match = matchesProduct(node,model);
                break;
            }
            DEVINST parent;
            if (CM_Get_Parent(&parent,node,0) != CR_SUCCESS) break;
            node = parent;
        }
        if (!match) continue;
        HKEY key = SetupDiOpenDevRegKey(devices,&dev,DICS_FLAG_GLOBAL,0,DIREG_DEV,KEY_QUERY_VALUE);
        if (key == INVALID_HANDLE_VALUE) continue;
        wchar_t value[80]{};
        DWORD bytes = sizeof value;
        LSTATUS read = RegGetValueW(key,nullptr,L"PortName",RRF_RT_REG_SZ,nullptr,value,&bytes);
        RegCloseKey(key);
        if (read != ERROR_SUCCESS) continue;
        std::wstring name(value);
        if (name.size() > 3 && name.compare(0,3,L"COM") == 0 &&
            name.find_first_not_of(L"0123456789",3) == name.npos) result.push_back({name,match == USBReportedModel});
    }
    SetupDiDestroyDeviceInfoList(devices);
    std::sort(result.begin(), result.end(), [](const auto &a,const auto &b) {
        return a.name.size()==b.name.size() ? a.name<b.name : a.name.size()<b.name.size();
    });
    result.erase(std::unique(result.begin(),result.end(),[](const auto &a,const auto &b){ return a.name==b.name; }),result.end());
    return result;
}

inline constexpr const wchar_t *defaultProfileKey = L"Software\\IchPrompteSongs\\MiniSpider FX";
inline Engine savedState(const wchar_t *profileKey) {
    Engine state = initial();
    DWORD pair{}, size = sizeof pair;
    if (RegGetValueW(HKEY_CURRENT_USER,profileKey,L"Defaultposition",RRF_RT_REG_DWORD,
                     nullptr,&pair,&size) == ERROR_SUCCESS && pair <= 65535) {
        state.left = state.lastLeft = leftPosition(static_cast<uint8_t>(pair));
        state.right = state.lastRight = static_cast<uint8_t>(pair >> 8);
    }
    return state;
}
enum class Phase { Closed, Opening, Open, Closing };
struct Snapshot {
    Phase phase;
    int active, level, left, right;
    std::wstring message;
};

struct SerialTransport {
    static DCB serialSettings() {
        DCB config{};
        config.DCBlength = sizeof config;
        config.BaudRate = 250000;
        config.fBinary = TRUE;
        config.ByteSize = 8;
        config.StopBits = TWOSTOPBITS;
        config.Parity = NOPARITY;
        // SetCommState rejects equal XON/XOFF characters even with flow control disabled.
        config.XonChar = 0x11;
        config.XoffChar = 0x13;
        return config;
    }
    static HANDLE openPort(const std::wstring &name, InterfaceModel model) {
        auto available = ports(model);
        if (std::none_of(available.begin(),available.end(),[&](const PortCandidate &p){ return p.name==name; })) {
            SetLastError(ERROR_DEVICE_NOT_CONNECTED);
            return INVALID_HANDLE_VALUE;
        }
        HANDLE handle = CreateFileW((L"\\\\.\\" + name).c_str(), GENERIC_READ|GENERIC_WRITE,
                                    0,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
        if (handle == INVALID_HANDLE_VALUE) return handle;
        DCB config = serialSettings();
        COMMTIMEOUTS limits{};
        limits.ReadIntervalTimeout = MAXDWORD;
        limits.WriteTotalTimeoutConstant = 80;
        if (!SetCommState(handle,&config) || !SetCommTimeouts(handle,&limits) ||
            !PurgeComm(handle,PURGE_TXCLEAR|PURGE_RXCLEAR)) {
            DWORD error = GetLastError();
            CloseHandle(handle);
            SetLastError(error);
            return INVALID_HANDLE_VALUE;
        }
        return handle;
    }
    static bool send(HANDLE handle, const Packet &packet) {
        DWORD count{};
        return WriteFile(handle,packet.data(),static_cast<DWORD>(packet.size()),&count,nullptr)
               && count == packet.size();
    }
    static void closePort(HANDLE handle) { CloseHandle(handle); }
};

struct Transport {
    std::vector<PortCandidate> (*list)(InterfaceModel) = ports;
    HANDLE (*open)(const std::wstring &,InterfaceModel) = SerialTransport::openPort;
    bool (*write)(HANDLE,const Packet &) = SerialTransport::send;
    void (*close)(HANDLE) = SerialTransport::closePort;
};

class Output {
    Transport transport;
    const wchar_t *profileKey;
    std::mutex gate;
    std::condition_variable changed;
    std::thread worker;
    Engine state = savedState(profileKey);
    Phase phase = Phase::Closed;
    std::wstring message = L"Ausgang geschlossen";

    void run(std::wstring name, InterfaceModel model) {
        HANDLE handle = transport.open(name,model);
        DWORD error = GetLastError();
        std::unique_lock lock(gate);
        if (handle == INVALID_HANDLE_VALUE) {
            message = error == ERROR_ACCESS_DENIED || error == ERROR_SHARING_VIOLATION ?
                L"Anschluss belegt · andere Lichtsoftware schließen" :
                L"Verbindung fehlgeschlagen · Windows-Fehler " + std::to_wstring(error);
            phase = Phase::Closed;
            return;
        }
        bool healthy = true;
        while (healthy) {
            // Snapshot under the lock, then release it before any driver call.
            // Opening and closing both send dark, and only this worker writes.
            bool closing = phase == Phase::Closing;
            if (closing || phase == Phase::Opening) blackout(&state);
            double time = seconds();
            Packet packet = render(state,time);
            double delay = 1./30;
            if (activePad(state)) delay = std::min(delay, std::max(0.,state.deadline-time));
            auto next = Clock::now() + std::chrono::duration<double>(delay);
            const bool lightFrame = state.look != DARK;
            lock.unlock();
            healthy = transport.write(handle,packet);
            lock.lock();
            if (!healthy || closing) break;
            if (phase == Phase::Opening) {
                phase = Phase::Open;
                message = name;
            }
            // Coalesce input until the next frame. A flood of stream duplicates
            // must never queue future light frames ahead of a deadline or blackout.
            changed.wait_until(lock,next,[&]{ return phase == Phase::Closing || (lightFrame && state.look == DARK); });
        }
        blackout(&state);
        phase = Phase::Closing;
        lock.unlock();
        transport.close(handle);
        lock.lock();
        phase = Phase::Closed;
        message = healthy ? L"Getrennt · Dunkelbefehl gesendet" : L"USB-Ausgabe unterbrochen · erneut verbinden";
    }

public:
    explicit Output(Transport io = {}, const wchar_t *key = defaultProfileKey)
        : transport(io), profileKey(key) {}
    std::vector<PortCandidate> availablePorts(InterfaceModel model) const { return transport.list(model); }
    ~Output() { stop(); }
    Snapshot snapshot() {
        std::lock_guard lock(gate);
        return {phase,activePad(state),state.level,state.left,state.right,message};
    }
    void connect(const std::wstring &name, InterfaceModel model) {
        if (snapshot().phase != Phase::Closed) return;
        if (worker.joinable()) worker.join();
        std::lock_guard lock(gate);
        state = savedState(profileKey);
        phase = Phase::Opening;
        message = L"Verbinde " + name + L" …";
        worker = std::thread(&Output::run,this,name,model);
    }
    void disconnect() {
        std::lock_guard lock(gate);
        if (phase == Phase::Closed) return;
        phase = Phase::Closing;
        blackout(&state);
        changed.notify_one();
    }
    void stop() {
        disconnect();
        if (worker.joinable()) worker.join();
    }
    bool play(int pad, bool fromStream) {
        std::lock_guard lock(gate);
        if (phase != Phase::Open || !press(state,pad,fromStream,seconds())) return false;
        changed.notify_one();
        return true;
    }
    void adjust(int control, int value) {
        std::lock_guard lock(gate);
        if (phase != Phase::Open) return;
        if (control == 0) state.level = static_cast<uint8_t>(value);
        else manualPosition(&state,static_cast<uint8_t>(control == 1 ? value : 255-value),control == 1);
        changed.notify_one();
    }
    bool save() {
        Snapshot snap = snapshot();
        if (snap.phase != Phase::Open) return false;
        DWORD pair = snap.left | (snap.right << 8);
        return RegSetKeyValueW(HKEY_CURRENT_USER,profileKey,L"Defaultposition",REG_DWORD,
                               &pair,sizeof pair) == ERROR_SUCCESS;
    }
};
}
