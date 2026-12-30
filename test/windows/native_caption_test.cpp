// Standalone Win32 smoke test. Run on a composited Windows desktop.
// cl /std:c++17 /EHsc /DNOMINMAX test\windows\native_caption_test.cpp windows\runner\native_caption.cpp user32.lib dwmapi.lib comctl32.lib
// The hosted job builds Release. Keep checks (including Win32 calls) active.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../../windows/runner/native_caption.h"

#include <cassert>
#include <iostream>

namespace {
NativeCaption caption;
UINT command = 0;
bool apply = false;

void Dispatch(HWND window, UINT msg) {
  MSG message;
  while (PeekMessageW(&message, window, msg, msg, PM_REMOVE)) {
    DispatchMessageW(&message);
  }
}

LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  // Keep the real maximize/restore exercise off-screen and inactive.
  if (apply && msg == WM_WINDOWPOSCHANGING) {
    auto pos = reinterpret_cast<WINDOWPOS*>(lp);
    pos->flags |= SWP_NOACTIVATE;
    if (!(pos->flags & SWP_NOMOVE)) {
      pos->x = GetSystemMetrics(SM_XVIRTUALSCREEN) - pos->cx - 100;
    }
  }
  if (auto result = caption.Handle(msg, wp, lp)) return *result;
  if (msg == WM_SYSCOMMAND) {
    // Observe the command without moving the test window onto a visible screen
    // or entering the modal system menu.
    command = static_cast<UINT>(wp) & 0xfff0;
    if (!apply || command == SC_CLOSE || command == SC_KEYMENU) return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}
}  // namespace

int main() {
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  WNDCLASSW cls{};
  cls.style = CS_DBLCLKS;
  cls.hInstance = GetModuleHandle(nullptr);
  cls.lpfnWndProc = WindowProc;
  cls.lpszClassName = L"VectorCaptionTest";
  const auto atom = RegisterClassW(&cls);
  assert(atom);
  HWND window = CreateWindowExW(
      WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, cls.lpszClassName, L"Vector QA", WS_OVERLAPPEDWINDOW,
      GetSystemMetrics(SM_XVIRTUALSCREEN) - 1600, 40, 1200, 620, nullptr,
      nullptr, cls.hInstance, nullptr);
  HWND child = CreateWindowW(L"STATIC", nullptr, WS_CHILD | WS_VISIBLE,
                             0, 0, 1200, 620, window, nullptr, nullptr, nullptr);
  assert(child);
  ShowWindow(window, SW_SHOWNOACTIVATE);
  assert(SetEnvironmentVariableW(L"VECTOR_SYSTEM_FRAME", L"1"));
  assert(caption.Enable(window, child) == 0);
  assert(!caption.Handle(WM_NCHITTEST, 0, 0));
  assert(SetEnvironmentVariableW(L"VECTOR_SYSTEM_FRAME", nullptr));
  int state = -1;
  caption.changed = [&](int value) { state = value; };
  const int inset = caption.Enable(window, child);
  assert(inset == 138 && state == 0);
  RECT rc{};
  GetClientRect(window, &rc);
  POINT p{0, 0};
  ClientToScreen(window, &p);
  const int dpi = GetDpiForWindow(window);
  auto point = [p](int x, int y) { return MAKELPARAM(p.x + x, p.y + y); };
  auto hit = [&](int x, int y) {
    return SendMessageW(window, WM_NCHITTEST, 0, point(x, y));
  };
  for (UINT scale : {96u, 120u, 144u}) {
    const int width = MulDiv(800, scale, 96);
    const int height = MulDiv(42, scale, 96);
    assert(!NativeCaption::ButtonAt(width, {width, 5}, scale));
    assert(!NativeCaption::ButtonAt(width, {width - 1, -1}, scale));
    assert(!NativeCaption::ButtonAt(80, {-1, 10}, scale));
    for (int i = 0; i < 3; ++i) {
      const int codes[] = {HTCLOSE, HTMAXBUTTON, HTMINBUTTON};
      const LONG x = width - MulDiv(23 + 46 * i, scale, 96);
      assert(NativeCaption::ButtonAt(width, {x, height - 1}, scale) == codes[i]);
      assert(!NativeCaption::ButtonAt(width, {x, height}, scale));
    }
  }
  caption.SetGap(rc.right, dpi, {400, 0, 500, 42});
  assert(hit(399, 20) == HTCLIENT);
  assert(hit(400, 20) == HTCAPTION);
  assert(hit(500, 20) == HTCLIENT);
  assert(hit(410, 42) == HTCLIENT);
  assert(hit(410, 1) == HTTOP);
  assert(hit(1, 1) == HTTOPLEFT);
  assert(hit(rc.right - 1, 1) == HTTOPRIGHT);
  // Windows needs the real non-client hit and hover for Snap Layouts.
  const int max_x = rc.right - MulDiv(69, dpi, 96);
  assert(SendMessageW(child, WM_NCHITTEST, 0, point(max_x, 20)) == HTTRANSPARENT);
  assert(!caption.Handle(WM_NCMOUSEMOVE, HTMAXBUTTON, point(max_x, 20)));
  assert(state == HTMAXBUTTON);
  SendMessageW(window, WM_NCMOUSELEAVE, 0, 0);
  assert(state == 0);
  assert(hit(-2, 60) == HTLEFT);
  assert(hit(rc.right + 2, 60) == HTRIGHT);
  assert(hit(410, rc.bottom + 2) == HTBOTTOM);
  assert(SendMessageW(child, WM_NCHITTEST, 0, point(420, 20)) == HTTRANSPARENT);
  for (int i = 0; i < 3; ++i) {
    const int expected[] = {HTCLOSE, HTMAXBUTTON, HTMINBUTTON};
    assert(hit(rc.right - MulDiv(23 + 46 * i, dpi, 96), MulDiv(16, dpi, 96)) == expected[i]);
  }
  std::cout << "Borders, caption buttons and child hit testing OK" << std::endl;
  SendMessageW(window, WM_NCLBUTTONDBLCLK, HTCAPTION, point(410, 20));
  std::cout << "Double click " << command << std::endl;
  assert(command == SC_MAXIMIZE);
  SendMessageW(window, WM_SYSCHAR, VK_SPACE, 0x20390001);
  std::cout << "Alt+Space " << command << std::endl;
  assert(command == SC_KEYMENU);
  command = 0;
  SendMessageW(child, WM_SYSCHAR, VK_SPACE, 0x20390001);
  Dispatch(window, WM_SYSCHAR);
  assert(command == SC_KEYMENU);
  command = 0;
  SendMessageW(child, WM_SYSKEYDOWN, VK_F4, 0x203e0001);
  Dispatch(window, WM_SYSCOMMAND);
  assert(command == SC_CLOSE);
  command = 0;
  SendMessageW(child, WM_SYSKEYDOWN, VK_F4, 0x603e0001);
  Dispatch(window, WM_SYSCOMMAND);
  assert(!command);
  caption.SetGap(rc.right - 1, dpi, {400, 0, 500, 46});
  assert(hit(410, 20) == HTCLIENT);
  caption.SetGap(rc.right, dpi + 48, {400, 0, 500, 46});
  assert(hit(410, 20) == HTCLIENT);
  // A press on close released over a different control must do nothing.
  command = 0;
  auto press = [&](int x, int target) {
    auto code = hit(x, 20);
    SendMessageW(window, WM_NCLBUTTONDOWN, code, point(x, 20));
    assert(GetCapture() == window);
    SendMessageW(window, WM_LBUTTONUP, 0, MAKELPARAM(target, 20));
    assert(!GetCapture());
    Dispatch(window, WM_SYSCOMMAND);
  };
  press(rc.right - 20, 200);
  assert(!command);
  for (int i = 0; i < 3; ++i) {
    const UINT commands[] = {SC_CLOSE, SC_MAXIMIZE, SC_MINIMIZE};
    const int x = rc.right - MulDiv(23 + 46 * i, dpi, 96);
    press(x, x);
    assert(command == commands[i]);
  }
  std::cout << "Commands + cancelled press + 96/120/144 DPI geometry OK" << std::endl;
  command = 0;
  SendMessageW(window, WM_NCLBUTTONDOWN, HTMAXBUTTON, point(max_x, 20));
  assert(state == (HTMAXBUTTON | 512));
  SendMessageW(window, WM_CANCELMODE, 0, 0);
  assert(!GetCapture() && !command && !state);
  apply = true;
  press(max_x, max_x);
  assert(command == SC_MAXIMIZE && IsZoomed(window) && (state & 256));
  caption.Command(HTMAXBUTTON);
  Dispatch(window, WM_SYSCOMMAND);
  assert(command == SC_RESTORE && !IsZoomed(window) && !(state & 256));
  caption.Command(HTMINBUTTON);
  Dispatch(window, WM_SYSCOMMAND);
  assert(command == SC_MINIMIZE && IsIconic(window));
  SendMessageW(window, WM_SYSCOMMAND, SC_RESTORE, 0);
  assert(!IsIconic(window));
  std::cout << "Fallback, child system keys, Snap hit, maximize/restore and minimize OK" << std::endl;
  caption.Detach();
  DestroyWindow(window);
  std::cout << "Stale geometry ignored. PASS" << std::endl;
}
