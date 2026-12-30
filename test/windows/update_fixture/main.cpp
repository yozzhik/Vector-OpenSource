#include <windows.h>
#include <filesystem>
#include <fstream>
#include <string>
namespace fs=std::filesystem;
int wmain(int argc,wchar_t**argv) {
 wchar_t base[32768]{}; GetEnvironmentVariableW(L"LOCALAPPDATA",base,32768);
 auto profile=fs::path(base)/L"Vector-OpenSource"/L"updates";
 if(argc>1 && std::wstring(argv[1])==L"parent") {
  for(int i=0;i<600;++i){if(fs::exists(profile/L"quit.signal"))return 0;Sleep(100);}return 12;
 }
 for(int i=1;i<argc;++i) {
  std::wstring a=argv[i];
  if(a.rfind(L"/DIR=",0)==0) {
   auto target=fs::path(a.substr(5));
   bool fail=fs::exists(fs::path(argv[0]).parent_path()/L"fail-mode");
   std::ofstream(target/L"version.txt")<<(fail?"bad":"new"); return fail?9:0;
  }
 }
 std::ofstream(profile/L"restarted.marker")<<"restarted";return 0;
}
