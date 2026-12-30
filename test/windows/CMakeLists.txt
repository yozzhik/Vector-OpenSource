cmake_minimum_required(VERSION 3.14)
project(VectorCaptionTests LANGUAGES CXX)

# Keep the test binary outside the installer and portable bundle.
add_executable(native_caption_test
  native_caption_test.cpp
  ../../windows/runner/native_caption.cpp
)
target_compile_features(native_caption_test PRIVATE cxx_std_17)
target_compile_definitions(native_caption_test PRIVATE NOMINMAX UNICODE _UNICODE)
target_link_libraries(native_caption_test PRIVATE comctl32 dwmapi user32)
enable_testing()
add_test(NAME caption COMMAND native_caption_test)
set_tests_properties(caption PROPERTIES TIMEOUT 20)
