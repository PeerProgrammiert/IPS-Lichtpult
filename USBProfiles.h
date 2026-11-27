#pragma once
#include <stdbool.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#endif

typedef enum { USBEurolite51860122, USBEnttec70304 } USBProfile;

static inline bool usbNameEquals(const char *reported, const char *name) {
#ifdef _WIN32
    return _stricmp(reported, name) == 0;
#else
    return strcasecmp(reported, name) == 0;
#endif
}

// A generic FTDI descriptor is only a candidate. The operator confirms the
// physical device before connecting. Never probe a port while listing.
typedef enum { USBExcluded, USBGenericFTDI, USBReportedModel } USBMatch;

static inline USBMatch usbCandidate(USBProfile profile, unsigned vendor, unsigned product, const char *name) {
    if (vendor != 0x0403 || product != 0x6001) return USBExcluded;
    if (!name || !*name || usbNameEquals(name, "FT232R USB UART") ||
        usbNameEquals(name, "FT245R USB FIFO") || usbNameEquals(name, "USB Serial Converter") ||
        usbNameEquals(name, "USB Serial Port")) return USBGenericFTDI;
    if (profile == USBEnttec70304)
        return usbNameEquals(name, "DMX USB PRO") || usbNameEquals(name, "ENTTEC DMX USB PRO") ? USBReportedModel : USBExcluded;
    return usbNameEquals(name, "Eurolite USB-DMX512 PRO Cable Interface") ? USBReportedModel : USBExcluded;
}
