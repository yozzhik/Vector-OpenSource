#include <windows.h>
#include <bcrypt.h>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iomanip>
#include <regex>
#include <sstream>
#include <string>
#include <vector>

namespace fs = std::filesystem;
using Log = std::function<void(const std::string&)>;

static std::wstring quote(const std::wstring& s) { return L"\"" + s + L"\""; }
static bool launch(const fs::path& exe, const std::wstring& args, PROCESS_INFORMATION& pi) {
  STARTUPINFOW si{}; si.cb = sizeof(si);
  std::wstring cmd = quote(exe.wstring()) + L" " + args;
  return CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE,
      0, nullptr, exe.parent_path().c_str(), &si, &pi) != FALSE;
}
static bool same_path(const fs::path& a, const fs::path& b) {
  std::error_code ec;
  const auto left = fs::weakly_canonical(a, ec);
  if (ec) return false;
  const auto right = fs::weakly_canonical(b, ec);
  return !ec && _wcsicmp(left.c_str(), right.c_str()) == 0;
}
static bool safe_entry(const fs::path& p) {
  const DWORD attr = GetFileAttributesW(p.c_str());
  return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_REPARSE_POINT);
}
static std::wstring file_sha256(const fs::path& file) {
  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  std::wstring result;
  DWORD object_size = 0, hash_size = 0, written = 0;
  if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) < 0) return result;
  auto cleanup = [&] { if (hash) BCryptDestroyHash(hash); BCryptCloseAlgorithmProvider(alg, 0); };
  if (BCryptGetProperty(alg, BCRYPT_OBJECT_LENGTH, reinterpret_cast<PUCHAR>(&object_size), sizeof(object_size), &written, 0) < 0 ||
      BCryptGetProperty(alg, BCRYPT_HASH_LENGTH, reinterpret_cast<PUCHAR>(&hash_size), sizeof(hash_size), &written, 0) < 0 ||
      hash_size != 32) { cleanup(); return result; }
  std::vector<unsigned char> object(object_size), digest(hash_size), buffer(65536);
  if (BCryptCreateHash(alg, &hash, object.data(), object_size, nullptr, 0, 0) < 0) { cleanup(); return result; }
  std::ifstream input(file, std::ios::binary);
  if (!input) { cleanup(); return result; }
  while (input) {
    input.read(reinterpret_cast<char*>(buffer.data()), buffer.size());
    const auto count = input.gcount();
    if (count > 0 && BCryptHashData(hash, buffer.data(), static_cast<ULONG>(count), 0) < 0) { cleanup(); return result; }
  }
  if (input.bad() || BCryptFinishHash(hash, digest.data(), hash_size, 0) < 0) { cleanup(); return result; }
  std::wostringstream text;
  text << std::hex << std::setfill(L'0');
  for (auto byte : digest) text << std::setw(2) << static_cast<int>(byte);
  result = text.str(); cleanup(); return result;
}
static bool copy_safe(const fs::path& source, const fs::path& dest, const Log& log) {
  try {
    if (!safe_entry(source) || fs::exists(dest)) return false;
    fs::create_directory(dest);
    for (const auto& entry : fs::recursive_directory_iterator(source)) {
      if (!safe_entry(entry.path())) { log("Backup rejected reparse entry"); return false; }
      const auto relative = entry.path().lexically_relative(source);
      if (relative.empty() || *relative.begin() == L"..") return false;
      const auto target = dest / relative;
      if (entry.is_directory()) fs::create_directories(target);
      else if (entry.is_regular_file()) fs::copy_file(entry.path(), target);
      else return false;
    }
    return true;
  } catch (const std::exception& e) { log(std::string("Backup failed: ") + e.what()); return false; }
}
static bool restore_backup(const fs::path& appdir, const fs::path& backup,
                           const fs::path& failed, const Log& log) {
  std::error_code ec;
  if (!safe_entry(backup) || fs::exists(failed)) return false;
  if (fs::exists(appdir)) {
    if (!safe_entry(appdir)) return false;
    fs::rename(appdir, failed, ec);
    if (ec) { log("Could not preserve failed install"); return false; }
  }
  fs::rename(backup, appdir, ec);
  if (!ec) { log("Previous application files restored"); return true; }
  log("Could not restore backup; backup retained");
  if (fs::exists(failed) && !fs::exists(appdir)) {
    std::error_code ignored;
    fs::rename(failed, appdir, ignored);
  }
  return false;
}

int wmain(int argc, wchar_t** argv) {
  if (argc != 7) return 2;
  const fs::path installer(argv[2]), ready(argv[3]), app(argv[4]), logpath(argv[5]);
  const std::wstring digest(argv[6]);
  const fs::path cancel(ready.wstring() + L".cancel");
  Log log = [&](const std::string& msg) { std::ofstream out(logpath, std::ios::app); out << msg << std::endl; };
  auto outcome = [&](const std::string& value) {
    const auto result = logpath.parent_path() / L"result.txt";
    const auto temp = logpath.parent_path() / (L"result-" + std::to_wstring(GetCurrentProcessId()) + L".tmp");
    { std::ofstream out(temp, std::ios::trunc); out << value; if (!out) return; }
    MoveFileExW(temp.c_str(), result.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
  };
  log("Native OSS updater started");
  try {
    wchar_t local[32768]{};
    const DWORD len = GetEnvironmentVariableW(L"LOCALAPPDATA", local, 32768);
    if (!len || len >= 32768) { log("Missing local profile base"); return 3; }
    const fs::path appdir = fs::path(local) / L"Programs" / L"Vector-OpenSource";
    const fs::path expectedLog = fs::path(local) / L"Vector-OpenSource" / L"updates" / L"native-update.log";
    if (!same_path(app, appdir / L"vector.exe") || !same_path(logpath, expectedLog) ||
        !safe_entry(appdir) || !safe_entry(app) || !safe_entry(installer) ||
        !same_path(installer.parent_path(), ready.parent_path()) ||
        !std::regex_match(installer.filename().wstring(), std::wregex(L"Vector-Setup-x64-[0-9]{1,9}\\.exe")) ||
        !std::regex_match(digest, std::wregex(L"[a-fA-F0-9]{64}")) ||
        _wcsicmp(file_sha256(installer).c_str(), digest.c_str()) != 0 ||
        fs::exists(cancel)) {
      log("Preflight rejected: wrong install identity, installer or SHA"); outcome("rejected"); return 3;
    }
    HANDLE parent = OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, wcstoul(argv[1], nullptr, 10));
    wchar_t image[32768]{}; DWORD imageLen = 32768;
    if (!parent || !QueryFullProcessImageNameW(parent, 0, image, &imageLen) || !same_path(fs::path(image), app)) {
      if (parent) CloseHandle(parent);
      log("Parent identity mismatch"); outcome("rejected"); return 3;
    }
    { std::ofstream out(ready); out << "ready"; if (!out) { CloseHandle(parent); return 4; } }
    DWORD wait = WAIT_TIMEOUT;
    for (int i = 0; i < 120; ++i) {
      if (fs::exists(cancel)) { CloseHandle(parent); log("Cancelled before install"); return 5; }
      wait = WaitForSingleObject(parent, 250);
      if (wait != WAIT_TIMEOUT) break;
    }
    CloseHandle(parent);
    if (wait != WAIT_OBJECT_0 || fs::exists(cancel)) { log("Parent exit timeout or cancelled"); return 5; }

    const auto suffix = std::to_wstring(GetCurrentProcessId()) + L"-" + std::to_wstring(GetTickCount64());
    const auto backup = appdir.parent_path() / (L"Vector-OpenSource.rollback-" + suffix);
    const auto failed = appdir.parent_path() / (L"Vector-OpenSource.failed-" + suffix);
    auto restart = [&]() {
      PROCESS_INFORMATION restarted{};
      if (!launch(app, L"", restarted)) { log("Vector launch failed " + std::to_string(GetLastError())); return false; }
      CloseHandle(restarted.hThread); CloseHandle(restarted.hProcess); log("Vector launched"); return true;
    };
    if (!copy_safe(appdir, backup, log)) {
      log("Update stopped before installer: no verified program-file backup");
      outcome("failed"); restart(); return 7;
    }
    log("Previous program files backed up");
    if (_wcsicmp(file_sha256(installer).c_str(), digest.c_str()) != 0) {
      log("Installer SHA changed after handoff"); outcome("rejected"); restart(); return 3;
    }
    PROCESS_INFORMATION pi{};
    const auto installLog = logpath.parent_path() / L"installer.log";
    const auto args = L"/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /DIR=" +
        quote(appdir.wstring()) + L" /LOG=" + quote(installLog.wstring());
    bool started = launch(installer, args, pi);
    DWORD code = 1;
    if (started) {
      CloseHandle(pi.hThread);
      WaitForSingleObject(pi.hProcess, INFINITE);
      GetExitCodeProcess(pi.hProcess, &code);
      CloseHandle(pi.hProcess);
    } else log("CreateProcess installer error " + std::to_string(GetLastError()));
    log("Installer exit code " + std::to_string(code));
    if (code == 0 && safe_entry(app)) {
      outcome("success");
      if (restart()) return 0;
      log("New executable could not be started; rollback requested");
    }
    if (restore_backup(appdir, backup, failed, log)) {
      outcome("rollback"); restart(); return 7;
    }
    outcome("failed"); log("Automatic rollback failed; backup retained");
    if (safe_entry(app)) restart();
    return 8;
  } catch (const std::exception& e) {
    log(std::string("Updater failed: ") + e.what());
    outcome("failed"); return 9;
  }
}
