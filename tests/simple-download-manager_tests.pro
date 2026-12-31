QT += core gui network quick quickcontrols2 testlib
unix:!macx: QT += dbus
win32: CONFIG += console
CONFIG += c++17 testcase
DEFINES += SDM_SOURCE_DIR=\\\"$$PWD/..\\\"
TARGET = simple-download-manager_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += ../src/backend.h ../src/engine.h ../src/portalpicker.h ../src/theme.h ../src/translator.h
SOURCES += simple-download-manager_tests.cpp ../src/backend.cpp ../src/engine.cpp ../src/portalpicker.cpp ../src/theme.cpp ../src/translator.cpp
