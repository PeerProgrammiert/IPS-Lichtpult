#pragma once
#include <windows.h>

// Call both functions from the window thread. triggerPad is called on network
// workers and must be thread-safe. Closing the panel only hides it.
void openStreamWindow(HWND owner, bool (*triggerPad)(int));
void closeStreamWindow();
