#include "USB.h"
#include <IOKit/serial/ioss.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/file.h>
#include <termios.h>
#include <unistd.h>

static int connectPort(const char *path) {
    int fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return -1;
    struct termios t;
    speed_t speed = 250000;
    if (flock(fd, LOCK_EX | LOCK_NB) || ioctl(fd, TIOCEXCL) || tcgetattr(fd, &t)) goto fail;
    cfmakeraw(&t);
    t.c_cflag = CLOCAL | CREAD | CS8 | CSTOPB;
    if (cfsetspeed(&t, B9600) || tcsetattr(fd, TCSANOW, &t) ||
        ioctl(fd, IOSSIOSPEED, &speed) || tcflush(fd, TCIOFLUSH)) goto fail;
    return fd;
fail: {
    int error = errno;
    close(fd);
    errno = error;
    return -1;
}}
// Both profiles use output label 6. The ENTTEC 70304 VCOM baud rate is a
// dummy value (API v1.44); the established Eurolite 250000/8N2 setup works for both.
static int sendSlots(int fd, const uint8_t *slots) {
    uint8_t packet[518] = {0x7e, 6, 1, 2, 0};
    memcpy(packet + 5, slots, 512);
    packet[517] = 0xe7;
    for (size_t offset = 0; offset < sizeof packet;) {
        ssize_t n = write(fd, packet + offset, sizeof packet - offset);
        if (n <= 0) return -1;
        offset += (size_t)n;
    }
    return 0;
}
static void releasePort(int fd) { close(fd); }
const OutputAdapter DMXProOutput = { connectPort, sendSlots, releasePort };
