#pragma once
#include <stdint.h>
typedef struct {
    int (*openPort)(const char *);
    int (*sendSlots)(int, const uint8_t *);
    void (*closePort)(int);
} OutputAdapter;
extern const OutputAdapter DMXProOutput;
