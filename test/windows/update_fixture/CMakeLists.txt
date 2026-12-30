cmake_minimum_required(VERSION 3.20)
project(UpdateFixture LANGUAGES CXX)
add_executable(UpdateFixture main.cpp)
target_compile_features(UpdateFixture PRIVATE cxx_std_17)
