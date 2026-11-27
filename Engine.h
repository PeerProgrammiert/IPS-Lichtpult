#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
typedef enum { DARK, BLUE, FLASH, PROGRAM } Look;
typedef struct {
    Look look;
    uint8_t left, right, level;
    double deadline;
    int pad;
    double started;
    uint8_t lastLeft, lastRight;
    bool holdLeft, holdRight;
} Engine;
static inline Engine initial(void) { return (Engine){ .look=DARK, .left=96, .right=136, .level=96, .lastLeft=96, .lastRight=136 }; }
static inline void blackout(Engine *e) {
    e->look = DARK;
    e->deadline = 0;
    e->holdLeft = e->holdRight = false;
}
enum { StrobeSeconds = 1, LeftOuterPosition = 48, LeftMinimum = 1 };
static inline uint8_t leftPosition(uint8_t value) {
    return value < LeftMinimum ? LeftMinimum : value;
}
static inline void trigger(Engine *e, double now) {
    if (e->look == FLASH && now < e->deadline) {
        blackout(e);
        return;
    }
    e->look = FLASH;
    e->deadline = now + StrobeSeconds;
}
static inline void manualPosition(Engine *e, uint8_t value, bool left) {
    if (e->look == FLASH) return;
    if (e->look == PROGRAM && e->pad == 5) {
        // Take over the movement cue. Hold the other motor at its last DMX target.
        blackout(e);
        e->holdRight = left;
        e->holdLeft = !left;
    }
    if (left) {
        e->left = leftPosition(value);
        e->holdLeft = false;
    } else {
        e->right = value;
        e->holdRight = false;
    }
}
static inline void startPad(Engine *e, int pad, double now) {
    static const double duration[] = {0,1,.3,.5,3,4,22.85,1.8};
    if (pad==9) { blackout(e); return; }
    if (pad==8) { trigger(e,now); return; }
    if (pad<1 || pad>7) return;
    if (e->look==PROGRAM && e->pad==pad && now<e->deadline) {
        blackout(e);
        return;
    }
    e->holdLeft = e->holdRight = false;
    e->look=PROGRAM;
    e->pad=pad;
    e->started=now;
    e->deadline=now+duration[pad];
}
static inline double envelope(double t,double length,double fade) {
    return fmax(0,fmin(1,fmin(t,length-t)/fade));
}
static inline void programFrame(const Engine *e,double t,uint8_t *slots) {
    unsigned mask=0;
    double gain=1;
    switch(e->pad) {
        case 1: mask=4; break;
        case 2: mask=1; gain=envelope(t,.3,.02); break;
        case 3: mask=15; gain=envelope(t,.5,.04); break;
        case 4: mask=1u<<((int)(t*4)%4); break;
        case 5: {
            bool outer=(int)t%2==0;
            slots[0]=outer?LeftOuterPosition:144; slots[2]=outer?208:88;
            mask=outer?5:6;
            gain=envelope(t-floor(t),1,.05);
            break;
        }
        case 6: {
            const double intro[]={1,.75,.6,.5};
            int step=0;
            while(step<4 && t>=intro[step]) { t-=intro[step]; step++; }
            double length=step<4?intro[step]:1;
            double fade=step<4?length*.2:.25;
            if(step==4) { step+=(int)t; t-=floor(t); }
            bool bright=step%2!=0;
            mask=bright?5:4;
            gain=(bright?1:100./255)*envelope(t,length,fade);
            break;
        }
        case 7: mask=11; gain=envelope(t,1.8,.25); break;
    }
    slots[5]=(uint8_t)lround(e->level*gain);
    for(int i=0;i<8;i++) if(mask & (1u<<(i%4)))
        slots[7+i]=(e->pad==7 && i%4==1)?180:255;
}
// Called on the controller queue, including when the main run loop is occupied.
static inline void frame(Engine *e, double now, uint8_t slots[512]) {
    if ((e->look == FLASH || e->look == PROGRAM) && now >= e->deadline) blackout(e);
    for (int i = 0; i < 512; i++) slots[i] = 0;
    slots[0] = e->holdLeft ? e->lastLeft : e->left;
    slots[2] = e->holdRight ? e->lastRight : e->right;
    if (e->look == PROGRAM) {
        programFrame(e,fmax(0,now-e->started),slots);
    } else if (e->look == BLUE) {
        slots[5] = e->level;
        slots[9] = slots[13] = 255;
    } else if (e->look == FLASH) {
        slots[0]=e->lastLeft; slots[2]=e->lastRight;
        for (int i = 5; i < 15; i++) slots[i] = 255;
    }
    e->lastLeft = slots[0];
    e->lastRight = slots[2];
}
