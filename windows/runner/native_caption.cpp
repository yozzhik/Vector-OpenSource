#include "native_caption.h"

#include <commctrl.h>
#include <windowsx.h>
#include <algorithm>

namespace {
int TopFrame(UINT dpi) {
  return GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}
bool Button(WPARAM hit) {
  return hit == HTMINBUTTON || hit == HTMAXBUTTON || hit == HTCLOSE;
}
}  // namespace

int NativeCaption::Enable(HWND window, HWND view) {
  if (!window_) {
    HIGHCONTRASTW contrast = {sizeof(HIGHCONTRASTW)};
    if (GetEnvironmentVariableW(L"VECTOR_SYSTEM_FRAME", nullptr, 0) ||
        (SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0)
         && (contrast.dwFlags & HCF_HIGHCONTRASTON)) ||
        !SetWindowSubclass(view, ViewProc, 1, reinterpret_cast<DWORD_PTR>(this))) {
      return 0;
    }
    window_ = window;
    view_ = view;
    if (!SetWindowPos(window, nullptr, 0, 0, 0, 0, SWP_FRAMECHANGED |
        SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE)) {
      Detach();
      return 0;
    }
  }
  state_ = -1;
  Update(0);
  return 3 * 46;  // 3 x 46 logical pixels, see WindowCaption.
}

int NativeCaption::ButtonAt(int right, POINT pt, UINT dpi) {
  if (pt.x < 0 || pt.x >= right || pt.y < 0 ||
      pt.y >= MulDiv(42, dpi, 96)) return 0;
  if (pt.x >= right - MulDiv(46, dpi, 96)) return HTCLOSE;
  if (pt.x >= right - MulDiv(92, dpi, 96)) return HTMAXBUTTON;
  if (pt.x >= right - MulDiv(138, dpi, 96)) return HTMINBUTTON;
  return 0;
}

void NativeCaption::Update(int hover) {
  const int state = hover | (IsZoomed(window_) ? 256 : 0) |
                    (pressed_ && pressed_ == hover ? 512 : 0);
  if (state_ == state) return;
  state_ = state;
  if (changed) changed(state);
}

void NativeCaption::Command(int hit) {
  if (!window_ || !Button(hit)) return;
  const WPARAM command = hit == HTCLOSE ? SC_CLOSE :
      hit == HTMINBUTTON ? SC_MINIMIZE :
      IsZoomed(window_) ? SC_RESTORE : SC_MAXIMIZE;
  // SC_CLOSE follows the normal Flutter WM_CLOSE / didRequestAppExit path.
  PostMessageW(window_, WM_SYSCOMMAND, command, 0);
}

void NativeCaption::Detach() {
  if (view_) {
    pressed_ = 0;
    if (GetCapture() == window_) ReleaseCapture();
    width_ = dpi_ = 0;
    RemoveWindowSubclass(view_, ViewProc, 1);
    view_ = nullptr;
    window_ = nullptr;
  }
}

void NativeCaption::SetGap(int width, int dpi, RECT gap) {
  width_ = width;
  dpi_ = dpi;
  gap_ = gap;
}

LRESULT NativeCaption::HitTest(LPARAM point) const {
  POINT pt{GET_X_LPARAM(point), GET_Y_LPARAM(point)};
  ScreenToClient(window_, &pt);
  const int dpi = GetDpiForWindow(window_);
  RECT client;
  GetClientRect(window_, &client);
  if (!IsZoomed(window_) && pt.y < std::min(TopFrame(dpi), MulDiv(4, dpi, 96))) {
    const int corner = GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi);
    if (pt.x < corner) return HTTOPLEFT;
    if (pt.x >= client.right - corner) return HTTOPRIGHT;
    return HTTOP;
  }
  if (int hit = ButtonAt(client.right, pt, dpi)) return hit;
  if (width_ == client.right && dpi_ == dpi && PtInRect(&gap_, pt)) {
    return HTCAPTION;
  }
  return HTCLIENT;
}

// A child HWND otherwise consumes hit testing before the frame gets a turn.
LRESULT CALLBACK NativeCaption::ViewProc(HWND hwnd, UINT msg, WPARAM wp,
                                         LPARAM lp, UINT_PTR id, DWORD_PTR data) {
  auto self = reinterpret_cast<NativeCaption*>(data);
  if (msg == WM_NCHITTEST && self->HitTest(lp) != HTCLIENT) {
    return HTTRANSPARENT;
  }
  // Flutter's child receives translated system keys while a text editor has
  // focus. Route the menu mnemonic to the top-level DefWindowProc once.
  if (msg == WM_SYSCHAR && wp == VK_SPACE && (lp & (1L << 29))) {
    if (!(lp & (1L << 30))) PostMessageW(self->window_, msg, wp, lp);
    return 0;
  }
  if (msg == WM_SYSKEYDOWN && wp == VK_F4 && (lp & (1L << 29))) {
    if (!(lp & (1L << 30))) self->Command(HTCLOSE);
    return 0;
  }
  return DefSubclassProc(hwnd, msg, wp, lp);
}

std::optional<LRESULT> NativeCaption::Handle(UINT msg, WPARAM wp, LPARAM lp) {
  if (!window_) return std::nullopt;
  if (msg == WM_NCCALCSIZE && wp) {
    auto& area = reinterpret_cast<NCCALCSIZE_PARAMS*>(lp)->rgrc[0];
    const LONG top = area.top;
    DefWindowProcW(window_, msg, wp, lp);  // Keep the side and bottom borders.
    area.top = top + (IsZoomed(window_) ? TopFrame(GetDpiForWindow(window_)) : 0);
    return 0;
  }
  if (msg == WM_NCHITTEST) {
    auto hit = HitTest(lp);
    if (hit != HTCLIENT) return hit;
    POINT pt{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
    ScreenToClient(window_, &pt);
    RECT client;
    GetClientRect(window_, &client);
    if (PtInRect(&client, pt)) return HTCLIENT;
  }
  if (msg == WM_GETMINMAXINFO) {
    auto info = reinterpret_cast<MINMAXINFO*>(lp);
    DefWindowProcW(window_, msg, wp, lp);
    info->ptMinTrackSize.x = std::max<LONG>(
        info->ptMinTrackSize.x, MulDiv(480, GetDpiForWindow(window_), 96));
    return 0;
  }
  if (msg == WM_SIZE) Update(0);
  if (msg == WM_NCMOUSEMOVE && Button(wp)) {
    if ((state_ & 255) != static_cast<int>(wp)) {
      TRACKMOUSEEVENT track = {sizeof(track), TME_LEAVE | TME_NONCLIENT, window_, 0};
      TrackMouseEvent(&track);
      Update(static_cast<int>(wp));
    }
    // Leave non-client hover visible to Windows 11 for Snap Layouts.
  } else if (msg == WM_NCMOUSELEAVE || msg == WM_NCMOUSEMOVE) {
    Update(0);
  }
  if ((msg == WM_NCLBUTTONDOWN || msg == WM_NCLBUTTONDBLCLK) && Button(wp)) {
    if (HitTest(lp) == static_cast<LRESULT>(wp)) {
      SetCapture(window_);
      if (GetCapture() == window_) {
        pressed_ = static_cast<int>(wp);
        Update(pressed_);
      }
    }
    return 0;
  }
  if (pressed_ && (msg == WM_CANCELMODE || msg == WM_CAPTURECHANGED)) {
    pressed_ = 0;
    Update(0);
    if (GetCapture() == window_) ReleaseCapture();
  }
  if (pressed_ && (msg == WM_MOUSEMOVE || msg == WM_LBUTTONUP ||
                   msg == WM_NCLBUTTONUP)) {
    POINT pt{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
    if (msg != WM_NCLBUTTONUP) ClientToScreen(window_, &pt);
    const int held = pressed_;
    const bool inside = HitTest(MAKELPARAM(pt.x, pt.y)) == held;
    if (msg == WM_MOUSEMOVE) {
      Update(inside ? held : 0);
    } else {
      pressed_ = 0;
      ReleaseCapture();
      Update(0);
      if (inside) Command(held);
    }
    return 0;
  }
  return std::nullopt;
}
