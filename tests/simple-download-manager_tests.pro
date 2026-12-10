QT += core gui quick quickcontrols2 testlib
CONFIG += c++17 testcase
TARGET = simple-download-manager_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += ../src/backend.h ../src/theme.h ../src/translator.h
SOURCES += simple-download-manager_tests.cpp ../src/backend.cpp ../src/theme.cpp ../src/translator.cpp
