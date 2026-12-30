#include <windows.h>
#include <filesystem>
#include <fstream>
#include <string>
namespace fs = std::filesystem;
static std::wstring quote(const std::wstring& s) { return L"\"" + s + L"\""; }
static bool launch(const fs::path& exe, const std::wstring& args, PROCESS_INFORMATION& pi) {
  STARTUPINFOW si{}; si.cb = sizeof(si);
  std::wstring cmd = quote(exe.wstring()) + L" " + args;
  return CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE,
      0, nullptr, exe.parent_path().c_str(), &si, &pi) != FALSE;
}
int wmain(int argc, wchar_t** argv) {
  if (argc != 6) return 2;
  const fs::path installer(argv[2]), ready(argv[3]), app(argv[4]), log(argv[5]);
  auto write = [&](const std::string& msg) { std::ofstream out(log, std::ios::app); out << msg << std::endl; };
  write("Native updater started");
  HANDLE parent = OpenProcess(SYNCHRONIZE, FALSE, wcstoul(argv[1], nullptr, 10));
  if (!parent || !fs::exists(installer) || !fs::exists(app)) {
    if (parent) CloseHandle(parent);
    write("Preflight failed"); return 3;
  }
  { std::ofstream out(ready); out << "ready"; if (!out) { CloseHandle(parent); return 4; } }
  DWORD wait = WaitForSingleObject(parent, 30000);
  CloseHandle(parent);
  if (wait != WAIT_OBJECT_0) { write("Parent exit timeout"); return 5; }
  PROCESS_INFORMATION pi{};
  const auto installLog = log.parent_path() / L"installer.log";
  bool started = launch(installer, L"/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /LOG=" + quote(installLog.wstring()), pi);
  DWORD code = 1;
  if (started) {
    CloseHandle(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess);
  } else { write("CreateProcess installer error " + std::to_string(GetLastError())); }
  write("Installer exit code " + std::to_string(code));
  PROCESS_INFORMATION restarted{};
  if (launch(app, L"", restarted)) {
    CloseHandle(restarted.hThread); CloseHandle(restarted.hProcess);
    write("Vector launched");
  } else { write("Vector launch failed " + std::to_string(GetLastError())); return 6; }
  return code == 0 ? 0 : 7;
}
