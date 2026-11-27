#pragma once
#include "../Engine.h"
#include <array>
#include <cstring>

namespace desk {
inline int activePad(const Engine &state) {
    if (state.look == FLASH) return 8;
    return state.look == PROGRAM ? state.pad : 0;
}

// A human may stop a running cue by touching its key again. Repeated stream
// events acknowledge the same cue without toggling it or extending its timer.
inline bool press(Engine &state, int pad, bool fromStream, double now) {
    if (pad < 1 || pad > 9) return false;
    if (!fromStream || pad != activePad(state) || now >= state.deadline)
        startPad(&state, pad, now);
    return true;
}

using Packet = std::array<uint8_t, 518>;
inline Packet render(Engine &state, double now) {
    Packet packet{0x7e, 6, 1, 2, 0};
    frame(&state, now, packet.data() + 5);
    packet.back() = 0xe7;
    return packet;
}
}
