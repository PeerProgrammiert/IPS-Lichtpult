#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef WINVER
#define WINVER 0x0A00
#endif
#define NTDDI_VERSION 0x0A000002
#ifndef UNICODE
#define UNICODE
#define _UNICODE
#endif
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <objidl.h>
#include <gdiplus.h>
#include <cmath>
#include <memory>
#include <windowsx.h>
#include "desk_face.h"
#include "desk_output.h"
#include "stream.h"

using namespace Gdiplus;

namespace {
constexpr wchar_t windowClass[] = L"MiniSpiderFXDesk";
constexpr int designW = face::width, designH = face::height;
enum Control { Port=10, Scan, Connect, Stream, Guide, Info, Save, Model, Byline, Brand, BrandFX, Fixture, Status, Saved,
               MasterTitle, LeftTitle, RightTitle, Value1=60,
               Master=30, Left, Right, Pad1=41 };
constexpr const wchar_t *titles[] = {
    L"Blaulicht",L"Geschenk · 1 Coin",L"Geschenk · 2–99 Coins",
    L"Geschenk · 100+ Coins",L"Special",L"Ankündigung",
    L"Finale",L"Strobo · 1 Sekunde",L"ALLES AUS"
};
constexpr DWORD accents[] = {
    0x309bff,0xff3341,0x2bd6a3,0xb06aff,0xff5bc7,0x39dce6,0xffbd39,0xa5c9ff,0xff413e
};
struct Png {
    IStream *stream{};
    std::unique_ptr<Image> image;
    bool load(HINSTANCE app, int id) {
        auto res = FindResourceW(app,MAKEINTRESOURCEW(id),RT_RCDATA);
        if (!res) return false;
        DWORD size = SizeofResource(app,res);
        auto data = LockResource(LoadResource(app,res));
        auto memory = GlobalAlloc(GMEM_MOVEABLE,size);
        if (!data || !memory) return false;
        void *ptr = GlobalLock(memory);
        if (!ptr) { GlobalFree(memory); return false; }
        memcpy(ptr,data,size);
        GlobalUnlock(memory);
        if (FAILED(CreateStreamOnHGlobal(memory,TRUE,&stream))) { GlobalFree(memory); return false; }
        image.reset(Image::FromStream(stream));
        return image && image->GetLastStatus() == Ok;
    }
    ~Png() {
        image.reset();
        if (stream) stream->Release();
    }
};
void setText(HWND control, const std::wstring &text) {
    int size = GetWindowTextLengthW(control);
    std::wstring current(size+1,L'\0');
    GetWindowTextW(control,current.data(),size+1);
    current.resize(size);
    if (current != text) { SetWindowTextW(control,text.c_str()); InvalidateRect(control,nullptr,FALSE); }
}
void enable(HWND control,bool value) {
    if (!!IsWindowEnabled(control) != value) EnableWindow(control,value);
}
struct Item {
    HWND control;
    int x,y,w,h;
    int textSize, weight;
    HFONT font{};
};
struct Desk;
LRESULT CALLBACK controlProc(HWND,UINT,WPARAM,LPARAM,UINT_PTR,DWORD_PTR);
struct Desk {
    HINSTANCE instance;
    HWND window{}, model{}, port{}, connect{}, scan{}, save{}, stream{}, status{}, saved{};
    HWND pads[9]{}, sliders[3]{}, values[3]{};
    int active = 0;
    bool streamAvailable = false;
    ULONGLONG offUntil = 0;
    int width = designW, height = designH;
    face::Backdrop backdrop;
    int dragY=0, dragValue=0;
    bool dragging=false;
    std::vector<Item> items;
    std::vector<HFONT> fonts;
    Png art[10];
    desk::Output output;
    explicit Desk(HINSTANCE h, desk::Transport io, const wchar_t *key):instance(h),output(io,key) {}
    ~Desk() {
        for (auto font:fonts) DeleteObject(font);
    }
    HWND add(int id,const wchar_t *cls,const wchar_t *name,DWORD style,
             int x,int y,int w,int h,int size=15,int weight=FW_NORMAL) {
        HWND ctl = CreateWindowExW(0,cls,name,WS_CHILD|WS_VISIBLE|style,0,0,1,1,window,
                    reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),instance,nullptr);
        items.push_back({ctl,x,y,w,h,size,weight});
        return ctl;
    }
    HWND button(int id,const wchar_t *name,int x,int y,int w) {
        return add(id,L"BUTTON",name,WS_TABSTOP|BS_OWNERDRAW,x,y,w,34,14,FW_SEMIBOLD);
    }
    HWND label(int id,const wchar_t *name,int x,int y,int w,int h,int size=15,int weight=FW_NORMAL) {
        return add(id,L"STATIC",name,SS_OWNERDRAW,x,y,w,h,size,weight);
    }
    HWND chooser(int id,const wchar_t *name,int x,int w) {
        HWND c=add(id,WC_COMBOBOXW,name,WS_TABSTOP|CBS_DROPDOWNLIST|WS_VSCROLL,x,103,w,220,14);
        SetWindowSubclass(c,controlProc,1,reinterpret_cast<DWORD_PTR>(this));
        return c;
    }
    desk::InterfaceModel selectedModel() const {
        return SendMessageW(model,CB_GETCURSEL,0,0)==1?desk::InterfaceModel::EnttecPro:desk::InterfaceModel::Eurolite;
    }
    void init() {
        label(Brand,L"IPS",27,8,54,39,30,FW_BOLD);
        label(BrandFX,L"Lichtpult",85,8,165,39,30,FW_BOLD);
        label(Byline,L"Peer Breier  ·  IchPrompteSongs",29,46,335,20,14);
        button(Guide,L"Kurzanleitung",516,22,132);
        stream=button(Stream,L"Connect Stream",658,22,150);
        button(Info,L"Produktinfo",818,22,118);
        label(0,L"USB-Interface",30,80,200,22,12,FW_SEMIBOLD);
        model=chooser(Model,L"USB-Interface",29,292);
        SendMessageW(model,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(L"Eurolite USB-DMX512 PRO"));
        SendMessageW(model,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(L"ENTTEC DMX USB PRO · experimentell"));
        SendMessageW(model,CB_SETCURSEL,0,0);
        label(0,L"Anschluss",335,80,123,22,12,FW_SEMIBOLD);
        port=chooser(Port,L"Anschluss",334,130);
        scan=button(Scan,L"Neu suchen",473,100,112);
        connect=button(Connect,L"Lampe verbinden",594,100,164);
        label(Fixture,L"A001  ·  17 Kanäle",774,103,150,26,15,FW_SEMIBOLD);
        for (int i=0;i<9;i++)
            pads[i]=add(Pad1+i,L"BUTTON",titles[i],BS_OWNERDRAW|WS_TABSTOP,
                        22+(i%3)*208,155+(i/3)*140,200,136);
        const wchar_t *names[]{L"Gesamthelligkeit",L"Leiste links",L"Leiste rechts"};
        const int rows[]{333,376,445};
        for (int i=0;i<3;i++) {
            label(MasterTitle+i,names[i],i==0?655:676,rows[i],i==0?283:178,26,i==0?19:16,FW_SEMIBOLD);
            if (i) values[i]=label(Value1+i,L"",864,rows[i],50,25,15,FW_SEMIBOLD);
            sliders[i]=add(Master+i,TRACKBAR_CLASSW,names[i],WS_TABSTOP|TBS_HORZ|TBS_NOTICKS,
                           i?675:698,i?rows[i]+23:150,i?240:195,i?34:183,21,FW_SEMIBOLD);
            SendMessageW(sliders[i],TBM_SETRANGE,FALSE,MAKELPARAM(i==1?LeftMinimum:0,255));
            SendMessageW(sliders[i],TBM_SETPAGESIZE,0,10);
            SetWindowSubclass(sliders[i],controlProc,1,reinterpret_cast<DWORD_PTR>(this));
        }
        save=button(Save,L"Default speichern",677,521,237);
        saved=label(Saved,L"",673,557,247,24,13);
        status=label(Status,L"",27,598,908,35,15,FW_SEMIBOLD);
        refreshPorts();
        layout();
        SetTimer(window,1,50,nullptr);
    }
    void refreshPorts(bool keep=true) {
        wchar_t previous[80]{};
        if (keep) GetWindowTextW(port,previous,80);
        SendMessageW(port,CB_RESETCONTENT,0,0);
        auto available=output.availablePorts(selectedModel());
        for (const auto &candidate:available) {
            auto i=SendMessageW(port,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(candidate.name.c_str()));
            if (i>=0) SendMessageW(port,CB_SETITEMDATA,i,candidate.reportedModel);
        }
        auto found=SendMessageW(port,CB_FINDSTRINGEXACT,static_cast<WPARAM>(-1),reinterpret_cast<LPARAM>(previous));
        if (previous[0] && found!=CB_ERR) SendMessageW(port,CB_SETCURSEL,found,0);
        else if (available.size()==1 && selectedModel()==desk::InterfaceModel::Eurolite)
            SendMessageW(port,CB_SETCURSEL,0,0);
        InvalidateRect(port,nullptr,FALSE);
        refresh();
    }
    void refresh() {
        if (!status) return;
        auto s = output.snapshot();
        bool open = s.phase == desk::Phase::Open, closed = s.phase == desk::Phase::Closed;
        auto count = SendMessageW(port,CB_GETCOUNT,0,0);
        LRESULT selected=SendMessageW(port,CB_GETCURSEL,0,0);
        bool hasPort=selected!=CB_ERR;
        enable(connect,open || (closed && hasPort));
        setText(connect,open?L"Lampe trennen":L"Lampe verbinden");
        enable(model,closed); enable(port,closed && count>0); enable(scan,closed);
        if (!open && streamAvailable) closeStreamWindow();
        streamAvailable = open;
        enable(stream,open);
        enable(save,open);
        int lit = s.active ? s.active : (open && GetTickCount64()<offUntil ? 9 : 0);
        for (int i=0;i<9;i++) {
            enable(pads[i],open);
            if ((lit==i+1)!=(active==i+1)) InvalidateRect(pads[i],nullptr,FALSE);
        }
        active=lit;
        int positions[]{s.level,s.left,255-s.right};
        const int displays[]{s.level,s.left,s.right};
        for (int i=0;i<3;i++) {
            enable(sliders[i],open && (i==0 || s.active!=8));
            if (SendMessageW(sliders[i],TBM_GETPOS,0,0)!=positions[i])
                SendMessageW(sliders[i],TBM_SETPOS,TRUE,positions[i]);
            if (values[i]) setText(values[i],std::to_wstring(displays[i]));
        }
        std::wstring description = s.message;
        if (open) {
            description += L" verbunden  ·  ";
            description += s.active ? titles[s.active-1] : L"Dunkel";
        } else if (closed && count==0 && description==L"Ausgang geschlossen") {
            description = L"Kein passendes USB-Interface gefunden · Kabel anschließen und „Neu suchen“ wählen";
        } else if (closed && !hasPort && description==L"Ausgang geschlossen") {
            description = L"Anschluss des gewählten USB-Interfaces auswählen";
        } else if (s.phase == desk::Phase::Closing) {
            description = L"Ausgabe wird beendet …";
        }
        if (hasPort && (open || closed)) {
            if (closed && description==L"Ausgang geschlossen") description=caption(port);
            bool named=SendMessageW(port,CB_GETITEMDATA,selected,0)==1;
            description+=named?L"  ·  USB-Modellname erkannt":L"  ·  FTDI-Anschluss – Modell am Gerät prüfen";
        }
        setText(status,description);
    }
    void layout() {
        if (!window) return;
        RECT rect{};
        GetClientRect(window,&rect);
        width = std::max<LONG>(1,rect.right);
        height = std::max<LONG>(1,rect.bottom);
        backdrop.rebuild(window,art[0].image.get(),width,height);
        if (items.empty()) return;
        float sx=float(width)/designW,sy=float(height)/designH;
        auto old = std::move(fonts);
        std::vector<std::pair<int,int>> specs;
        for (auto &item:items) {
            std::pair key{std::max(9,int(std::lround(item.textSize*std::min(sx,sy)))),item.weight};
            auto match = std::find(specs.begin(),specs.end(),key);
            size_t idx = match-specs.begin();
            if (match==specs.end()) {
                specs.push_back(key);
                fonts.push_back(CreateFontW(-key.first,0,0,0,key.second,FALSE,FALSE,FALSE,
                    DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,
                    DEFAULT_PITCH|FF_DONTCARE,L"Segoe UI"));
            }
            item.font=fonts[idx];
            SendMessageW(item.control,WM_SETFONT,reinterpret_cast<WPARAM>(item.font),FALSE);
            if (item.control==port || item.control==model)
                SendMessageW(item.control,CB_SETITEMHEIGHT,static_cast<WPARAM>(-1),std::max(16L,lround(24*sy)));
            MoveWindow(item.control,lround(item.x*sx),lround(item.y*sy),lround(item.w*sx),lround(item.h*sy),TRUE);
        }
        for (auto font:old) DeleteObject(font);
        InvalidateRect(window,nullptr,TRUE);
    }
    void text(HDC dc,HWND child,std::wstring caption,RECT r,UINT alignment,DWORD ink) {
        auto item=std::find_if(items.begin(),items.end(),[&](const Item &i){return i.control==child;});
        auto old=SelectObject(dc,item!=items.end() && item->font?item->font:GetStockObject(DEFAULT_GUI_FONT));
        SetTextColor(dc,RGB((ink>>16)&255,(ink>>8)&255,ink&255));
        SetBkMode(dc,TRANSPARENT);
        DrawTextW(dc,caption.c_str(),static_cast<int>(caption.size()),&r,
                  DT_NOPREFIX|DT_SINGLELINE|DT_VCENTER|DT_END_ELLIPSIS|alignment);
        SelectObject(dc,old);
    }
    std::wstring caption(HWND c) {
        int size=GetWindowTextLengthW(c);
        std::wstring result(size+1,L'\0');
        GetWindowTextW(c,result.data(),size+1);
        result.resize(size);
        return result;
    }
    void drawItem(const DRAWITEMSTRUCT &item) {
        HWND c=item.hwndItem;
        HDC dc=item.hDC;
        RECT r{}; GetClientRect(c,&r);
        int id=GetDlgCtrlID(c);
        backdrop.paint(window,c,dc);
        bool enabled=IsWindowEnabled(c);
        bool focused=(item.itemState & (ODS_FOCUS|ODS_NOFOCUSRECT))==ODS_FOCUS;
        if (item.CtlType==ODT_STATIC) {
            DWORD ink=0xf9eee4;
            if (id==BrandFX || id==Saved || id==Value1+1 || id==Value1+2) ink=0xffc270;
            else if (id==Byline || id==Fixture || id==0) ink=0xdccfc4;
            UINT align=id==MasterTitle || id==Saved?DT_CENTER:
                       id==Value1+1 || id==Value1+2 || id==Fixture?DT_RIGHT:DT_LEFT;
            text(dc,c,caption(c),r,align,ink);
            return;
        }
        bool down=(item.itemState & ODS_SELECTED)!=0;
        if (id>=Pad1 && id<Pad1+9) {
            Graphics g(dc);
            g.SetSmoothingMode(SmoothingModeAntiAlias);
            g.ScaleTransform(r.right/200.f,r.bottom/136.f);
            int pad=id-Pad1;
            face::pad(g,art[pad+1].image.get(),accents[pad],active==pad+1,down,focused);
            return;
        }
        float sx=float(width)/designW,sy=float(height)/designH,fw=r.right/sx,fh=r.bottom/sy;
        {
            Graphics g(dc);
            g.SetSmoothingMode(SmoothingModeAntiAlias);
            g.ScaleTransform(sx,sy);
            bool primary=id==Connect && enabled;
            auto box=RectF(1,down?3:1,fw-3,fh-5);
            face::rounded(g,RectF(1,3,fw-3,fh-4),7,0x151317,0x161418);
            face::rounded(g,box,7,primary?0x74532e:0x50494c,primary?0x45331f:0x2a262b);
            face::edge(g,box,7,face::color(primary?0xc89556:0x756965));
            if (focused) face::focus(g,RectF(4,box.Y+3,fw-9,box.Height-6),5);
        }
        if (down) OffsetRect(&r,0,lround(2*sy));
        text(dc,c,caption(c),r,DT_CENTER,enabled?(id==Connect || id==Save?0xffdaa1:0xf6eee7):0xb3a8a3);
    }
    void drawControl(HWND c,HDC dc) {
        RECT r{}; GetClientRect(c,&r);
        int id=GetDlgCtrlID(c);
        bool enabled=IsWindowEnabled(c);
        bool focused=GetFocus()==c && !(SendMessageW(c,WM_QUERYUISTATE,0,0)&UISF_HIDEFOCUS);
        backdrop.paint(window,c,dc);
        if (id==Model || id==Port) {
            float sx=float(width)/designW,sy=float(height)/designH,fw=r.right/sx,fh=r.bottom/sy;
            {
                Graphics g(dc); g.SetSmoothingMode(SmoothingModeAntiAlias);
                g.ScaleTransform(sx,sy);
                RectF box(1,1,fw-3,fh-3);
                face::rounded(g,box,5,0x211e23,0x373137);
                face::edge(g,box,5,face::color(focused?0xffc270:0x81726b));
                Pen chevron(face::color(enabled?0xffcb82:0xac9d91),1.5f);
                g.DrawLine(&chevron,fw-19,fh/2-2,fw-15,fh/2+2);
                g.DrawLine(&chevron,fw-15,fh/2+2,fw-11,fh/2-2);
            }
            auto current=caption(c);
            if (current.empty() && id==Port)
                current=SendMessageW(c,CB_GETCOUNT,0,0)?L"Auswählen …":L"Kein Anschluss";
            r.left+=lround(10*sx); r.right-=lround(26*sx);
            text(dc,c,current,r,DT_LEFT,enabled?0xf8eee5:0xc6b8ad);
            return;
        }
        int value=static_cast<int>(SendMessageW(c,TBM_GETPOS,0,0));
        int min=static_cast<int>(SendMessageW(c,TBM_GETRANGEMIN,0,0));
        float fraction=float(value-min)/(255-min);
        {
            Graphics g(dc); g.SetSmoothingMode(SmoothingModeAntiAlias);
            if (id==Master) {
                float scale=std::min(r.right/195.f,r.bottom/183.f);
                g.TranslateTransform(r.right*.5f,r.bottom*.5f);
                g.ScaleTransform(scale,scale);
                face::dial(g,fraction,enabled,focused);
            } else {
                g.ScaleTransform(r.right/240.f,r.bottom/34.f);
                face::slider(g,fraction,enabled,focused);
            }
        }
        if (id==Master) text(dc,c,std::to_wstring(value),r,DT_CENTER,enabled?0xffdea6:0xcdba9e);
    }
    void pointRange(HWND c,int x,int y) {
        RECT r{}; GetClientRect(c,&r);
        int min=static_cast<int>(SendMessageW(c,TBM_GETRANGEMIN,0,0));
        double position=GetDlgCtrlID(c)==Master ? dragValue+(dragY-y)*255.0/(r.bottom*0.78) :
                        min+(x*(240.0/r.right)-14)*(255-min)/212;
        SendMessageW(c,TBM_SETPOS,TRUE,std::clamp<long>(lround(position),min,255));
        SendMessageW(window,WM_HSCROLL,TB_THUMBTRACK,reinterpret_cast<LPARAM>(c));
    }
    void guide() {
        std::wstring path(32768,L'\0');
        DWORD count = GetModuleFileNameW(nullptr,path.data(),static_cast<DWORD>(path.size()));
        path.resize(count);
        auto sep=path.find_last_of(L"\\/");
        path.resize(sep==path.npos?0:sep+1);
        path += L"Kurzanleitung.pdf";
        if (reinterpret_cast<INT_PTR>(ShellExecuteW(window,L"open",path.c_str(),nullptr,nullptr,SW_SHOWNORMAL))<=32)
            MessageBoxW(window,L"Die Kurzanleitung konnte nicht geöffnet werden. Sie liegt im Programmordner neben IPSLichtpult.exe.",L"Kurzanleitung",MB_OK|MB_ICONINFORMATION);
    }
    void closeOutputs() {
        output.disconnect();
        closeStreamWindow();
        output.stop();
    }
};
LRESULT CALLBACK controlProc(HWND c,UINT msg,WPARAM wp,LPARAM lp,UINT_PTR id,DWORD_PTR ref) {
    auto self=reinterpret_cast<Desk*>(ref);
    int control=GetDlgCtrlID(c);
    bool isRange=control>=Master && control<=Right;
    switch (msg) {
    case WM_ERASEBKGND: return 1;
    case WM_PAINT: {
        PAINTSTRUCT ps{}; HDC dc=BeginPaint(c,&ps);
        self->drawControl(c,dc); EndPaint(c,&ps); return 0;
    }
    case WM_PRINTCLIENT: self->drawControl(c,reinterpret_cast<HDC>(wp)); return 0;
    case WM_LBUTTONDOWN:
        if (!isRange || !IsWindowEnabled(c)) break;
        SetFocus(c); SetCapture(c);
        self->dragging=true; self->dragY=GET_Y_LPARAM(lp);
        self->dragValue=static_cast<int>(SendMessageW(c,TBM_GETPOS,0,0));
        if (control!=Master) self->pointRange(c,GET_X_LPARAM(lp),GET_Y_LPARAM(lp));
        return 0;
    case WM_MOUSEMOVE:
        if (isRange && self->dragging && GetCapture()==c) {
            self->pointRange(c,GET_X_LPARAM(lp),GET_Y_LPARAM(lp)); return 0;
        } break;
    case WM_LBUTTONUP:
        if (isRange && self->dragging && GetCapture()==c) {
            self->pointRange(c,GET_X_LPARAM(lp),GET_Y_LPARAM(lp));
            ReleaseCapture(); return 0;
        } break;
    case WM_CAPTURECHANGED: if (isRange) self->dragging=false; break;
    case WM_ENABLE: case WM_SETFOCUS: case WM_KILLFOCUS: case WM_UPDATEUISTATE:
    case TBM_SETPOS: case CB_SETCURSEL:
        InvalidateRect(c,nullptr,FALSE); break;
    case WM_NCDESTROY: RemoveWindowSubclass(c,controlProc,id); break;
    }
    return DefSubclassProc(c,msg,wp,lp);
}
Desk *app = nullptr;
bool streamPad(int pad) { return app->output.play(pad,true); }

LRESULT CALLBACK deskProc(HWND w,UINT msg,WPARAM wp,LPARAM lp) {
    switch (msg) {
    case WM_CREATE:
        app->window=w;
        app->init();
        return 0;
    case WM_COMMAND: {
        int id=LOWORD(wp);
        if ((id==Port || id==Model) && HIWORD(wp)==CBN_SELCHANGE) {
            if (id==Model) app->refreshPorts(false);
            else app->refresh();
            return 0;
        }
        if (HIWORD(wp)!=BN_CLICKED) break;
        if (id>=Pad1 && id<Pad1+9) {
            if (app->output.play(id-Pad1+1,false) && id==Pad1+8)
                app->offUntil=GetTickCount64()+180;
        } else switch(id) {
        case Scan: app->refreshPorts(); break;
        case Connect:
            if (app->output.snapshot().phase==desk::Phase::Open) {
                app->output.disconnect();
                closeStreamWindow();
            } else {
                wchar_t port[80]{};
                GetWindowTextW(app->port,port,80);
                if (port[0]) {
                    setText(app->saved,L"");
                    app->output.connect(port,app->selectedModel());
                }
            }
            break;
        case Save: setText(app->saved,app->output.save()?L"Positionen gespeichert":L"Speichern fehlgeschlagen"); break;
        case Info:
            MessageBoxW(w,L"IPS Lichtpult · Version 1.2\n\nEurolite USB-DMX512 PRO Cable Interface (51860122)\nENTTEC DMX USB PRO · 1. Generation (70304) · experimentell\nMiniSpider · A001 · 17-Kanal-Modus\n\nKontakt: peer@ichpromptesongs.de\nwww.ichpromptesongs.de/tools\n\nPeer Breier · IchPrompteSongs",L"Produktinfo",MB_OK|MB_ICONINFORMATION);
            break;
        case Stream: openStreamWindow(w,streamPad); break;
        case Guide: app->guide(); break;
        }
        app->refresh();
        return 0;
    }
    case WM_HSCROLL: {
        HWND control=reinterpret_cast<HWND>(lp);
        int i=GetDlgCtrlID(control)-Master;
        if (i>=0 && i<3) app->output.adjust(i,static_cast<int>(SendMessageW(control,TBM_GETPOS,0,0)));
        app->refresh();
        return 0;
    }
    case WM_TIMER: app->refresh(); return 0;
    case WM_DRAWITEM: app->drawItem(*reinterpret_cast<DRAWITEMSTRUCT*>(lp)); return TRUE;
    case WM_ERASEBKGND: return 1;
    case WM_PAINT: {
        PAINTSTRUCT paint{};
        auto dc=BeginPaint(w,&paint);
        app->backdrop.paint(w,w,dc);
        EndPaint(w,&paint);
        return 0;
    }
    case WM_SIZE: if (wp!=SIZE_MINIMIZED) app->layout(); return 0;
    case WM_GETMINMAXINFO: {
        auto info=reinterpret_cast<MINMAXINFO*>(lp);
        HMONITOR monitor=MonitorFromWindow(w,MONITOR_DEFAULTTONEAREST);
        MONITORINFO mi{}; mi.cbSize=sizeof mi; GetMonitorInfoW(monitor,&mi);
        int dpi=GetDpiForWindow(w); if (!dpi) dpi=96;
        info->ptMinTrackSize.x=std::min<LONG>(MulDiv(770,dpi,96),mi.rcWork.right-mi.rcWork.left);
        info->ptMinTrackSize.y=std::min<LONG>(MulDiv(525,dpi,96),mi.rcWork.bottom-mi.rcWork.top);
        break;
    }
    case WM_DPICHANGED: {
        auto r=reinterpret_cast<RECT*>(lp);
        SetWindowPos(w,nullptr,r->left,r->top,r->right-r->left,r->bottom-r->top,SWP_NOACTIVATE|SWP_NOZORDER);
        return 0;
    }
    case WM_POWERBROADCAST:
        if (wp==PBT_APMSUSPEND) app->closeOutputs();
        return TRUE;
    case WM_QUERYENDSESSION: app->closeOutputs(); return TRUE;
    case WM_CLOSE: app->closeOutputs(); DestroyWindow(w); return 0;
    case WM_DESTROY: KillTimer(w,1); PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(w,msg,wp,lp);
}
int run(HINSTANCE instance,int show,desk::Transport transport = {},const wchar_t *key = desk::defaultProfileKey) {
    Desk desk(instance,transport,key);
    app=&desk;
    for (int i=0;i<10;i++) if (!desk.art[i].load(instance,100+i)) {
        MessageBoxW(nullptr,L"Die eingebetteten Pultgrafiken konnten nicht geladen werden.",L"IPS Lichtpult",MB_OK|MB_ICONERROR);
        return 1;
    }
    INITCOMMONCONTROLSEX cc{sizeof cc,ICC_BAR_CLASSES|ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&cc);
    WNDCLASSEXW wc{};
    wc.cbSize=sizeof wc;
    wc.hInstance=instance;
    wc.lpfnWndProc=deskProc;
    wc.lpszClassName=windowClass;
    wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);
    wc.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(1));
    if (!RegisterClassExW(&wc)) return 1;
    int dpi=GetDpiForSystem();
    RECT area{}; SystemParametersInfoW(SPI_GETWORKAREA,0,&area,0);
    RECT bounds{0,0,MulDiv(designW,dpi,96),MulDiv(designH,dpi,96)};
    DWORD style=WS_OVERLAPPEDWINDOW|WS_CLIPCHILDREN;
    AdjustWindowRectExForDpi(&bounds,style,FALSE,0,dpi);
    int width=std::min(bounds.right-bounds.left,area.right-area.left);
    int height=std::min(bounds.bottom-bounds.top,area.bottom-area.top);
    HWND window=CreateWindowExW(WS_EX_CONTROLPARENT,windowClass,L"IPS Lichtpult",
        style,area.left+(area.right-area.left-width)/2,area.top+(area.bottom-area.top-height)/2,
        width,height,nullptr,nullptr,instance,nullptr);
    if (!window) return 1;
    ShowWindow(window,show);
    UpdateWindow(window);
    MSG msg{};
    BOOL result;
    while ((result=GetMessageW(&msg,nullptr,0,0))>0) {
        HWND root=msg.hwnd?GetAncestor(msg.hwnd,GA_ROOT):nullptr;
        if (root && IsDialogMessageW(root,&msg)) continue;
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    app=nullptr;
    return result<0?1:static_cast<int>(msg.wParam);
}
}
#ifndef MINISPIDER_DESK_TEST
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR,int show) {
    HRESULT com=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    GdiplusStartupInput input;
    ULONG_PTR token{};
    if (GdiplusStartup(&token,&input,nullptr)!=Ok) {
        if (SUCCEEDED(com)) CoUninitialize();
        return 1;
    }
    int result=run(instance,show);
    GdiplusShutdown(token);
    if (SUCCEEDED(com)) CoUninitialize();
    return result;
}

#endif
