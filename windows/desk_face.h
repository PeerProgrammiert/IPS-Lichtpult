// The controls stay native Win32 BUTTON, COMBOBOX and TRACKBAR windows. Their
// painted surfaces share a cached background, so the weave crosses their edges.
#pragma once
namespace face {
using namespace Gdiplus;
constexpr int width = 960, height = 640;

Color color(DWORD rgb, BYTE alpha=255) {
    return Color(alpha, (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255);
}
DWORD mix(DWORD a, DWORD b, float t) {
    auto channel = [&](int n) { return DWORD(std::lround(((a>>n)&255)*(1-t)+((b>>n)&255)*t)); };
    return channel(16)<<16 | channel(8)<<8 | channel(0);
}
void path(GraphicsPath &p, RectF r, REAL radius) {
    REAL d=2*std::min(radius, std::min(r.Width,r.Height)*.5f);
    p.AddArc(r.X,r.Y,d,d,180,90);
    p.AddArc(r.GetRight()-d,r.Y,d,d,270,90);
    p.AddArc(r.GetRight()-d,r.GetBottom()-d,d,d,0,90);
    p.AddArc(r.X,r.GetBottom()-d,d,d,90,90);
    p.CloseFigure();
}
void rounded(Graphics &g, RectF r, REAL radius, DWORD top, DWORD bottom, REAL angle=90) {
    GraphicsPath p;
    path(p,r,radius);
    LinearGradientBrush brush(r,color(top),color(bottom),angle);
    g.FillPath(&brush,&p);
}
void edge(Graphics &g, RectF r, REAL radius, Color ink, REAL thickness=1) {
    GraphicsPath p;
    path(p,r,radius);
    Pen pen(ink,thickness);
    g.DrawPath(&pen,&p);
}
void ellipse(Graphics &g, RectF r, DWORD top, DWORD bottom) {
    LinearGradientBrush brush(r,color(top),color(bottom),74.f);
    g.FillEllipse(&brush,r);
}
void arc(Graphics &g, REAL radius, REAL sweep, DWORD ink, BYTE alpha, REAL thickness) {
    if (sweep<=0) return;
    Pen pen(color(ink,alpha),thickness);
    pen.SetLineCap(LineCapRound,LineCapRound,DashCapRound);
    g.DrawArc(&pen,-radius,-radius,2*radius,2*radius,135.f,sweep);
}
void focus(Graphics &g, RectF r, REAL radius) {
    GraphicsPath p;
    path(p,r,radius);
    Pen pen(color(0xffdc99),1.5f);
    pen.SetDashStyle(DashStyleDash);
    g.DrawPath(&pen,&p);
}
class Backdrop {
    HDC memory{};
    HBITMAP bitmap{};
    HGDIOBJ previous{};
    void release() {
        if (previous) SelectObject(memory,previous);
        if (bitmap) DeleteObject(bitmap);
        if (memory) DeleteDC(memory);
        memory=nullptr; bitmap=nullptr; previous=nullptr;
    }
public:
    ~Backdrop() { release(); }
    void rebuild(HWND window, Image *weave, int w, int h) {
        release();
        HDC screen=GetDC(window);
        memory=CreateCompatibleDC(screen);
        bitmap=CreateCompatibleBitmap(screen,w,h);
        ReleaseDC(window,screen);
        if (!memory || !bitmap) { release(); return; }
        previous=SelectObject(memory,bitmap);
        Graphics g(memory);
        g.ScaleTransform(float(w)/width,float(h)/height);
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.Clear(color(0x222025));
        TextureBrush fabric(weave,WrapModeTileFlipXY,Rect(280,5,160,57));
        g.FillRectangle(&fabric,0,0,width,height);
        // Fade the cloth into a warm-lit header and a recessed connection strip.
        RectF panel(0,0,width,height);
        LinearGradientBrush wash(panel,color(0x967064,31),color(0x100f17,74),35.f);
        g.FillRectangle(&wash,panel);
        rounded(g,RectF(17,77,926,69),9,0x3c373b,0x242226);
        edge(g,RectF(17,77,926,69),9,color(0x655953));
        Pen seam(color(0x665a56,190),1);
        g.DrawLine(&seam,651,162,651,563);
        g.DrawLine(&seam,675,366,916,366);
        rounded(g,RectF(0,594,width,55),1,0x302c30,0x1c1b1f);
        g.DrawLine(&seam,0,594,width,594);
    }
    void paint(HWND window,HWND child,HDC dc) const {
        RECT r{}; GetClientRect(child,&r);
        POINT p{}; MapWindowPoints(child,window,&p,1);
        if (memory) BitBlt(dc,0,0,r.right,r.bottom,memory,p.x,p.y,SRCCOPY);
        else FillRect(dc,&r,static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
    }
};
void pad(Graphics &g, Image *legend, DWORD tint, bool lit, bool pushed, bool focused) {
    // Same socket, diagonal keycap light and 2x icon artwork as the Mac desk.
    RectF box(7,7,186,116);
    if (lit) {
        for (int spread=7;spread>=1;--spread)
            edge(g,RectF(7-spread,8-spread,186+spread*2,115+spread*2),18+spread,
                 color(tint,static_cast<BYTE>(18+(7-spread)*10)),2);
    }
    rounded(g,RectF(4,9,192,123),21,0x100e13,0x4b3b43);
    rounded(g,RectF(7,10,186,118),19,0x100e11,0x130f16);
    box.Y+=pushed?4:lit?1:0;
    DWORD top=mix(0x67535f,tint,lit?.87f:.04f);
    DWORD bottom=mix(0x211a25,tint,lit?.29f:.025f);
    rounded(g,box,17,top,bottom,52);
    edge(g,box,17,color(lit?mix(tint,0xffffff,.28f):0x8f777c));
    g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
    g.DrawImage(legend,RectF(19,box.Y+7,162,102));
    if (focused) focus(g,RectF(box.X+4,box.Y+4,box.Width-8,box.Height-8),14);
}
void dial(Graphics &g, float fraction, bool enabled, bool focused) {
    // Local coordinates are centred on the shaft. The amber scale covers 270°.
    DWORD amber=enabled?0xffaf23:0xae8351;
    for (int i=11;i>0;--i) {
        Pen pen(color(0xf28a2f,static_cast<BYTE>(4+(12-i)*2)),2.f);
        REAL radius=78+i;
        g.DrawEllipse(&pen,-radius,-radius,2*radius,2*radius);
    }
    ellipse(g,RectF(-81,-80,162,164),0x141319,0x625550);
    ellipse(g,RectF(-79,-80,158,158),0x4a454a,0x17171c);
    arc(g,69,270,0x121115,255,10);
    arc(g,69,270*fraction,0xea711e,77,13);
    arc(g,69,270*fraction,0xff8b12,210,8);
    arc(g,69,270*fraction,amber,255,4);
    ellipse(g,RectF(-60,-59,120,122),0x131217,0x393238);
    ellipse(g,RectF(-57,-58,114,114),0x665e68,0x211c24);
    ellipse(g,RectF(-55,-57,110,111),0x504951,0x252027);
    REAL angle=(135+270*fraction)*3.14159265f/180;
    Pen index(color(enabled?0xffcf7c:0xac916e),3);
    index.SetLineCap(LineCapRound,LineCapRound,DashCapRound);
    g.DrawLine(&index,44*std::cos(angle),44*std::sin(angle),52*std::cos(angle),52*std::sin(angle));
    if (focused) {
        Pen ring(color(0xffdc99),1.5f);
        ring.SetDashStyle(DashStyleDash);
        g.DrawEllipse(&ring,-84.f,-84.f,168.f,168.f);
    }
}
void slider(Graphics &g, float fraction, bool enabled, bool focused) {
    rounded(g,RectF(9,13,222,9),4,0x120f14,0x594d4a);
    rounded(g,RectF(10,14,220,6),3,0x0c0c0f,0x232027);
    Pen mark(color(0xb19a7f),1);
    for (int i=0;i<5;i++) g.DrawLine(&mark,14.f+53.f*i,25.f,14.f+53.f*i,i%2?28.f:30.f);
    REAL x=14+212*fraction;
    rounded(g,RectF(x-9,6,18,26),6,0x100e15,0x36291e);
    rounded(g,RectF(x-8.5f,4,17,25),5.5f,enabled?0xffdd85:0xa99373,enabled?0xa85b12:0x6d5b46);
    edge(g,RectF(x-8.5f,4,17,25),5.5f,color(enabled?0xffbf50:0x9f876e),.85f);
    if (focused) focus(g,RectF(1,1,238,32),5);
}
} // namespace face
