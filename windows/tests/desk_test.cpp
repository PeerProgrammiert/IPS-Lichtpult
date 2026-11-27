// Native Windows harness. Every port passed to the desk is a memory recorder.
// Build this file instead of desk.cpp and link the regular resources and stream.cpp.
#define MINISPIDER_DESK_TEST
#include "../desk.cpp"
#include <atomic>
#include <cstdio>
#include <cstdlib>

namespace {
struct Sample { double at; desk::Packet packet; };
std::vector<Sample> samples;
std::vector<std::wstring> opened;
std::vector<desk::InterfaceModel> openedModels;
std::mutex recorder;
std::atomic_bool failWrite{false};
std::wstring key;

void check(bool ok,const char *what) {
    if (!ok) { std::fprintf(stderr,"FAIL: %s\n",what); std::fflush(stderr); std::_Exit(1); }
}
template<class F> bool waitFor(F condition,int ms=2500) {
    double end=desk::seconds()+double(ms)/1000;
    while (!condition() && desk::seconds()<end) Sleep(5);
    return condition();
}
std::vector<Sample> recording() {
    std::lock_guard lock(recorder);
    return samples;
}
bool dark(const desk::Packet &packet) {
    return std::all_of(packet.begin()+10,packet.end()-1,[](auto byte){ return byte==0; });
}
bool strobe(const desk::Packet &packet) {
    return std::all_of(packet.begin()+10,packet.begin()+20,[](auto byte){return byte==255;});
}
desk::Transport simulated{
    [](desk::InterfaceModel model){ return std::vector<desk::PortCandidate>{{L"COM94",false},{L"COM95",model==desk::InterfaceModel::EnttecPro}}; },
    [](const std::wstring &name,desk::InterfaceModel model)->HANDLE {
        std::lock_guard lock(recorder); opened.push_back(name); openedModels.push_back(model);
        return reinterpret_cast<HANDLE>(1);
    },
    [](HANDLE,const desk::Packet &packet) {
        check(packet[0]==0x7e && packet[1]==6 && packet[2]==1 && packet[3]==2 &&
              packet[4]==0 && packet[517]==0xe7,"Eurolite Pro framing");
        if (failWrite) return false;
        std::lock_guard lock(recorder);
        samples.push_back({desk::seconds(),packet}); return true;
    },
    [](HANDLE){}
};

void outputTests() {
    DCB config = desk::SerialTransport::serialSettings();
    check(config.DCBlength==sizeof(DCB) && config.BaudRate==250000 && config.ByteSize==8 &&
          config.Parity==NOPARITY && config.StopBits==TWOSTOPBITS && config.fBinary &&
          !config.fInX && !config.fOutX && !config.fOutxCtsFlow &&
          config.XonChar!=config.XoffChar,"valid 250000/8N2 Windows device control block");
    check(desk::supportedId(L"FTDIBUS\\VID_0403+PID_6001+COPY-A\\0000"),"FTDI child ID");
    check(desk::supportedId(L"USB\\vid_0403&pid_6001\\COPY-B"),"second FTDI cable");
    check(!desk::supportedId(L"USB\\VID_0403&PID_6002\\VID_0403&PID_6001"),"ignore USB instance serial");
    check(!desk::supportedId(L"USB\\VID_0403&PID_60010\\A"),"reject related product");
    check(!desk::supportedId(L"OTHER\\VID_0403&PID_6001\\A"),"reject non-USB bus");
    check(usbCandidate(USBEnttec70304,0x0403,0x6001,"DMX USB PRO") &&
          !usbCandidate(USBEurolite51860122,0x0403,0x6001,"DMX USB PRO"),"first generation descriptor");
    check(!usbCandidate(USBEnttec70304,0x0403,0x6001,"DMX USB PRO MK2") &&
          !usbCandidate(USBEnttec70304,0x0403,0x6001,"OPEN DMX USB") &&
          !usbCandidate(USBEnttec70304,0x0403,0x6001,"GPS receiver"),"reject different products");
    desk::Output output(simulated,key.c_str());
    check(!output.play(8,true),"offline events rejected");
    output.connect(L"COM94",desk::InterfaceModel::Eurolite);
    check(waitFor([&]{return output.snapshot().phase==desk::Phase::Open;}),"opened dark");
    check(dark(recording().front().packet),"first packet dark");
    auto start=desk::seconds();
    check(output.play(8,false),"strobe started");
    Sleep(300);
    for (int i=0;i<1600;i++) check(output.play(8,true),"stream duplicate accepted");
    Sleep(830);
    auto list=recording();
    auto first=std::find_if(list.begin(),list.end(),[](auto &s){return strobe(s.packet);});
    check(first!=list.end(),"strobe transmitted");
    auto off=std::find_if(first,list.end(),[](auto &s){return dark(s.packet);});
    check(off!=list.end(),"strobe extinguishes while foreground sleeps");
    double elapsed=off->at-start;
    check(elapsed>=0.99 && elapsed<1.10 && list.size()<50,"deadline and bounded frame traffic");
    std::printf("Strobe dark after %.3f s with 1600 duplicates; %zu total frames\n",elapsed,list.size());
    for (int p=1;p<=8;p++) {
        check(output.play(p,false) && output.snapshot().active==p,"all scene entries");
        check(output.play(p,false) && output.snapshot().active==0,"same manual key cancels");
    }
    output.play(6,false);
    output.play(9,true);
    check(output.snapshot().active==0,"stream blackout");
    output.stop();
    check(dark(recording().back().packet),"final packet dark");
    output.connect(L"COM95",desk::InterfaceModel::EnttecPro);
    check(waitFor([&]{return output.snapshot().phase==desk::Phase::Open;}),"second cable");
    {
        std::lock_guard lock(recorder);
        check(openedModels.size()==2 && openedModels.front()==desk::InterfaceModel::Eurolite &&
              openedModels.back()==desk::InterfaceModel::EnttecPro,"explicit interface model reaches open");
        check(dark(samples.back().packet),"ENTTEC first frame dark");
    }
    failWrite=true;
    check(waitFor([&]{return output.snapshot().phase==desk::Phase::Closed;}),"write failure closes");
    check(!output.play(1,true),"failed output rejects events");
    failWrite=false;
}
void screenshot(HWND w) {
    RECT r{}; GetClientRect(w,&r);
    HDC src=GetDC(w), target=CreateCompatibleDC(src);
    HBITMAP bitmap=CreateCompatibleBitmap(src,r.right,r.bottom);
    auto prev=SelectObject(target,bitmap);
    check(BitBlt(target,0,0,r.right,r.bottom,src,0,0,SRCCOPY),"client capture");
    SelectObject(target,prev);
    BITMAPINFO info{}; info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);
    info.bmiHeader.biWidth=r.right; info.bmiHeader.biHeight=r.bottom;
    info.bmiHeader.biPlanes=1; info.bmiHeader.biBitCount=32;
    std::vector<BYTE> data(r.right*r.bottom*4);
    check(!!GetDIBits(target,bitmap,0,r.bottom,data.data(),&info,DIB_RGB_COLORS),"captured client pixels");
    BITMAPFILEHEADER head{};
    head.bfType=0x4d42; head.bfOffBits=sizeof head+sizeof info.bmiHeader;
    head.bfSize=head.bfOffBits+data.size();
    FILE *f=fopen("desk-check.bmp","wb");
    check(f!=nullptr,"open client image");
    fwrite(&head,sizeof head,1,f); fwrite(&info.bmiHeader,sizeof info.bmiHeader,1,f);
    fwrite(data.data(),data.size(),1,f); fclose(f);
    DeleteObject(bitmap); DeleteDC(target); ReleaseDC(w,src);
}
void uiTests() {
    HWND w{};
    check(waitFor([&]{w=FindWindowW(windowClass,nullptr); return w && IsWindowVisible(w);},10000),"desk visible");
    auto ctl=[&](int id){return GetDlgItem(w,id);};
    auto click=[&](int id){ SendMessageW(ctl(id),BM_CLICK,0,0); };
    auto choose=[&](int id,int index) {
        SendMessageW(ctl(id),CB_SETCURSEL,index,0);
        SendMessageW(w,WM_COMMAND,MAKEWPARAM(id,CBN_SELCHANGE),reinterpret_cast<LPARAM>(ctl(id)));
    };
    check(!IsWindowEnabled(ctl(Pad1)) && !IsWindowEnabled(ctl(Connect)),"multiple ports require selection");
    check(SendMessageW(ctl(Model),CB_GETCURSEL,0,0)==0,"Eurolite is the default model");
    check(ctl(Guide) && ctl(Info) && ctl(Stream),"guide, info and stream present");
    check(SendMessageW(ctl(Port),CB_GETCOUNT,0,0)==2,"both USB cables listed");
    auto contains=[&](int id,const wchar_t *text) {
        wchar_t msg[1024]{}; GetWindowTextW(ctl(id),msg,1024);
        return wcsstr(msg,text)!=nullptr;
    };
    choose(Port,1);
    check(contains(Status,L"FTDI-Anschluss"),"generic USB candidate identified before opening");
    click(Connect);
    check(waitFor([&]{ return IsWindowEnabled(ctl(Pad1)); }),"desk armed");
    { std::lock_guard lock(recorder); check(opened.back()==L"COM95","selected second cable"); }
    auto slide=[&](int id,int pos) {
        SendMessageW(ctl(id),TBM_SETPOS,TRUE,pos);
        SendMessageW(w,WM_HSCROLL,TB_THUMBTRACK,reinterpret_cast<LPARAM>(ctl(id)));
    };
    // Drive the skinned native controls through their pointer and keyboard paths.
    RECT dial{}; GetClientRect(ctl(Master),&dial);
    int y=dial.bottom/2;
    SendMessageW(ctl(Master),WM_LBUTTONDOWN,MK_LBUTTON,MAKELPARAM(30,y));
    SendMessageW(ctl(Master),WM_MOUSEMOVE,MK_LBUTTON,MAKELPARAM(30,y-20));
    SendMessageW(ctl(Master),WM_LBUTTONUP,0,MAKELPARAM(30,y-20));
    int newLevel=static_cast<int>(SendMessageW(ctl(Master),TBM_GETPOS,0,0));
    check(newLevel>96,"vertical dial drag");
    SendMessageW(ctl(Master),WM_KEYDOWN,VK_RIGHT,0);
    SendMessageW(ctl(Master),WM_KEYUP,VK_RIGHT,0);
    check(SendMessageW(ctl(Master),TBM_GETPOS,0,0)==newLevel+1,"native arrow-key dial adjustment");
    RECT slider{}; GetClientRect(ctl(Left),&slider);
    SendMessageW(ctl(Left),WM_LBUTTONDOWN,MK_LBUTTON,MAKELPARAM(slider.right-1,10));
    SendMessageW(ctl(Left),WM_LBUTTONUP,0,MAKELPARAM(slider.right-1,10));
    check(SendMessageW(ctl(Left),TBM_GETPOS,0,0)==255,"slider pointer reaches maximum");
    slide(Left,31); slide(Right,50); slide(Master,217);
    check(waitFor([]{ auto p=recording().back().packet; return p[5]==31 && p[7]==205; }),"independent opposite tilt");
    click(Save); click(Pad1);
    check(waitFor([]{ auto p=recording().back().packet; return p[10]==217 && p[14]==255 && p[18]==255; }),"blue pad and master");
    click(Pad1);
    check(waitFor([]{ return dark(recording().back().packet); }),"manual blue toggle");
    click(Pad1+7);
    check(waitFor([&]{ return !IsWindowEnabled(ctl(Left)) && !IsWindowEnabled(ctl(Right)); }),"strobe locks both tilt sliders");
    click(Pad1+8);
    check(waitFor([]{ return dark(recording().back().packet); }),"ALLES AUS");
    SendMessageW(ctl(Pad1+5),WM_LBUTTONDOWN,MK_LBUTTON,MAKELPARAM(24,24));
    SendMessageW(ctl(Pad1+5),WM_LBUTTONUP,0,MAKELPARAM(24,24));
    check(waitFor([]{ return !dark(recording().back().packet); }),"announcement");
    SendMessageW(w,WM_CHANGEUISTATE,MAKEWPARAM(UIS_SET,UISF_HIDEFOCUS),0);
    RedrawWindow(w,nullptr,nullptr,RDW_INVALIDATE|RDW_UPDATENOW|RDW_ALLCHILDREN);
    Sleep(100);
    screenshot(w);
    auto checkCaption=[&](int id) {
        HWND c=ctl(id);
        wchar_t str[100]{}; int n=GetWindowTextW(c,str,100);
        RECT bounds{}; GetClientRect(c,&bounds);
        HDC dc=GetDC(c); auto old=SelectObject(dc,reinterpret_cast<HGDIOBJ>(SendMessageW(c,WM_GETFONT,0,0)));
        SIZE measured{}; GetTextExtentPoint32W(dc,str,n,&measured); SelectObject(dc,old); ReleaseDC(c,dc);
        check(n>0 && measured.cx<=bounds.right,"complete brand and author at desktop sizes");
    };
    RECT original{}; GetWindowRect(w,&original);
    for (auto size:{SIZE{780,535},SIZE{1200,850}}) {
        SetWindowPos(w,nullptr,0,0,size.cx,size.cy,SWP_NOMOVE|SWP_NOACTIVATE|SWP_NOZORDER);
        checkCaption(Brand); checkCaption(Byline);
    }
    SetWindowPos(w,nullptr,0,0,original.right-original.left,original.bottom-original.top,
                 SWP_NOMOVE|SWP_NOACTIVATE|SWP_NOZORDER);
    SendMessageW(w,WM_POWERBROADCAST,PBT_APMSUSPEND,0);
    check(waitFor([&]{return !IsWindowEnabled(ctl(Pad1));}),"suspend disarms desk");
    check(dark(recording().back().packet),"suspend sends dark");
    choose(Model,1);
    check(SendMessageW(ctl(Port),CB_GETCURSEL,0,0)==CB_ERR && !IsWindowEnabled(ctl(Connect)),
          "experimental model requires explicit port selection");
    choose(Port,1);
    check(contains(Status,L"USB-Modellname erkannt"),"reported product distinguished before opening");
    choose(Port,0); click(Connect);
    check(waitFor([&]{return IsWindowEnabled(ctl(Pad1));}),"reconnect after suspend");
    { std::lock_guard lock(recorder);
      check(opened.back()==L"COM94" && openedModels.back()==desk::InterfaceModel::EnttecPro,"experimental selection reaches transport");
    }
    check(SendMessageW(ctl(Left),TBM_GETPOS,0,0)==31 && SendMessageW(ctl(Right),TBM_GETPOS,0,0)==50
          && SendMessageW(ctl(Master),TBM_GETPOS,0,0)==96,"saved tilt restores, master resets");
    click(Pad1+4);
    SendMessageW(w,WM_CLOSE,0,0);
    check(dark(recording().back().packet),"closing window sends dark");
}
}
int main() {
    key=L"Software\\IchPrompteSongs\\MiniSpiderFX-Softwaretest-"+std::to_wstring(GetCurrentProcessId());
    outputTests();
    HRESULT com=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    GdiplusStartupInput in;
    ULONG_PTR token{};
    check(GdiplusStartup(&token,&in,nullptr)==Ok,"GDI+ startup");
    std::thread controls(uiTests);
    int result=run(GetModuleHandleW(nullptr),SW_SHOWNOACTIVATE,simulated,key.c_str());
    controls.join();
    GdiplusShutdown(token);
    if (SUCCEEDED(com)) CoUninitialize();
    RegDeleteKeyW(HKEY_CURRENT_USER,key.c_str());
    check(result==0,"desk exit");
    std::puts("PASS Native x64 desk, simulated USB packets, defaults, suspend and disconnect");
}
