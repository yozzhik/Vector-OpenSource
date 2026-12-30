#ifndef RUNNER_NATIVE_CAPTION_H_
#define RUNNER_NATIVE_CAPTION_H_

#include <windows.h>
#include <optional>
#include <functional>

// Win32 owns non-client input and window commands. Flutter paints the glyphs
// on its own opaque child surface, and reports the draggable gap.
class NativeCaption {
 public:
  int Enable(HWND window, HWND view);
  void SetGap(int width, int dpi, RECT gap);
  void Detach();
  void Command(int hit);
  std::function<void(int)> changed;
  static int ButtonAt(int right, POINT pt, UINT dpi);
  std::optional<LRESULT> Handle(UINT msg, WPARAM wp, LPARAM lp);

 private:
  static LRESULT CALLBACK ViewProc(HWND, UINT, WPARAM, LPARAM, UINT_PTR,
                                   DWORD_PTR);
  LRESULT HitTest(LPARAM point) const;
  HWND window_ = nullptr;
  HWND view_ = nullptr;
  void Update(int hover);
  int state_ = 0;
  int pressed_ = 0;
  RECT gap_ = {};
  int width_ = 0;
  int dpi_ = 0;
};

#endif
