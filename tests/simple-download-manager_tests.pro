QT += core gui network dbus quick quickcontrols2 testlib
CONFIG += c++17 testcase
DEFINES += SDM_SOURCE_DIR=\\\"$$PWD/..\\\"
TARGET = simple-download-manager_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += ../src/backend.h ../src/portalpicker.h ../src/theme.h ../src/translator.h
SOURCES += simple-download-manager_tests.cpp ../src/backend.cpp ../src/portalpicker.cpp ../src/theme.cpp ../src/translator.cpp
